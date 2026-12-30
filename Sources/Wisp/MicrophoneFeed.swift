import AVFoundation
import Accelerate
import Combine
import CoreAudio
import WispCore
import os

/// Runs the audio engine on its own queue, because starting one can block for a second with a Bluetooth microphone.
/// Rebuilds the engine when the input device changes, and finds the input that carries the voice. `MicrophonePick` says which device.
final class MicrophoneFeed: @unchecked Sendable {
    typealias AudioHandler = @Sendable (AVAudioPCMBuffer) -> Void
    typealias SoundHandler = @MainActor (SpeechEnd.Sound) -> Void
    typealias LiveHandler = @MainActor (Bool) -> Void

    struct Report: Equatable {
        /// `isLive` means sound is arriving now, `hasAudio` that some has arrived at all.
        var isStopped = false, isLive = false, hasAudio = false
        /// How often sound began to arrive.
        var beginnings = 0
        var error: DictationError?
    }

    private static let tapFrames: AVAudioFrameCount = 2048
    private static let spareFrames = 64.0
    private static let settleDelay: TimeInterval = 0.25
    private static let maximumFailures = 10
    /// How long a chosen microphone may run without handing over anything. A wireless one needs about a second.
    static let patience: TimeInterval = 1.5
    private static let quiet = -50.0, loud = -12.0  // decibels

    private let format: AVAudioFormat
    private let pick: MicrophonePick
    private let makeSource: @Sendable () -> any SoundSource
    private let ownVoice: OwnVoice?
    private let onAudio: AudioHandler
    private let onSound: SoundHandler
    private let onLive: LiveHandler
    private let patience: TimeInterval
    private let report = OSAllocatedUnfairLock(initialState: Report())
    private let queue = DispatchQueue(label: "com.valen.wisp.microphone", qos: .userInitiated)

    // Used only on `queue`.
    private var source: (any SoundSource)?
    private var changes: AnyCancellable?
    /// Microphones that come and go. Only looked at when one was chosen, because otherwise the engine tells.
    private var arrivals: AnyCancellable?
    private var picked: MicrophonePick.Pick?
    /// The chosen one failed or stayed silent. For the rest of this hold macOS's own is better than none.
    private var hasGivenUpOnChosen = false
    private var failures = 0
    private var isStopped: Bool { report.withLock { $0.isStopped } }

    /// `onSound` describes each piece of sound after `onAudio` got it. `onLive` tells when sound starts to arrive and when it
    /// stops, because an engine can take a second to start.
    init(
        format: AVAudioFormat, pick: MicrophonePick, makeSource: @escaping @Sendable () -> any SoundSource,
        patience: TimeInterval = MicrophoneFeed.patience, ownVoice: OwnVoice? = nil,
        onAudio: @escaping AudioHandler, onSound: @escaping SoundHandler, onLive: @escaping LiveHandler
    ) {
        self.format = format
        self.pick = pick
        self.makeSource = makeSource
        self.patience = patience
        self.ownVoice = ownVoice
        self.onAudio = onAudio
        self.onSound = onSound
        self.onLive = onLive
    }

    /// The root mean square of every channel, or nothing for a buffer without sound.
    static func channelLevels(of buffer: AVAudioPCMBuffer) -> [Float] {
        guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { return [] }
        return (0..<Int(buffer.format.channelCount)).map { channel in
            vDSP.rootMeanSquare(UnsafeBufferPointer(start: channels[channel], count: Int(buffer.frameLength)))
        }
    }

    /// Turns a root mean square into 0 to 1 on a decibel scale, so normal speech moves it clearly.
    static func meterLevel(of loudness: Float) -> Double {
        let decibels = 20 * log10(Double(loudness))  // minus infinity for silence, which ends up as 0
        return min(max((decibels - quiet) / (loud - quiet), 0), 1)
    }

    /// How loud it is where voices are, for whoever has to tell one from the room.
    static func voiceLevel(of buffer: AVAudioPCMBuffer, in band: inout VoiceBand?) -> Double {
        guard let channels = buffer.floatChannelData, buffer.frameLength > 0 else { return -.infinity }
        var next = band ?? VoiceBand(sampleRate: buffer.format.sampleRate)
        defer { band = next }
        return next.decibels(of: (0..<Int(buffer.format.channelCount)).map { UnsafeBufferPointer(start: channels[$0], count: Int(buffer.frameLength)) })
    }

    /// When the last sound in a buffer was made. `time` is when the device had its first frame, and `latency` is how much
    /// older the sound was by then. Without a time it arrived just now.
    static func end(of buffer: AVAudioPCMBuffer, at time: AVAudioTime, latency: TimeInterval) -> ContinuousClock.Instant {
        guard time.isHostTimeValid else { return .now - .seconds(latency) }
        let now = AVAudioTime.seconds(forHostTime: mach_absolute_time())
        let end = AVAudioTime.seconds(forHostTime: time.hostTime) + Double(buffer.frameLength) / buffer.format.sampleRate
        return .now - .seconds(max(now - end, 0) + latency)
    }

    func start() {
        queue.async {
            self.watchArrivals()
            self.open()
        }
    }

    private func watchArrivals() {
        guard pick.chosen != nil, !isStopped else { return }
        arrivals = pick.microphones.watch(queue) { [weak self] in self?.rebuildSoon() }
    }

    /// Safe to call at any time and more than once. An engine that is still starting is closed as soon as it is up.
    func stop(completion: @escaping @MainActor @Sendable (Report) -> Void = { _ in }) {
        report.withLock { $0.isStopped = true }
        queue.async {
            self.arrivals = nil
            self.close()
            let final = self.report.withLock { $0 }
            DispatchQueue.main.async { completion(final) }
        }
    }

    private func open() {
        guard !isStopped else { return }
        close()
        let before = report.withLock { $0.beginnings }
        do {
            try startEngine()
            failures = 0
            report.withLock { $0.error = nil }
            expectSound(after: before)
        } catch {
            close()
            note(error)
            hasGivenUpOnChosen = hasGivenUpOnChosen || picked?.isAskedFor == true
            failures += 1
            guard failures < Self.maximumFailures else { return }
            queue.asyncAfter(deadline: .now() + Self.settleDelay) { self.open() }
        }
    }

    /// An engine can start without an error and then stay silent, or stop by itself again and again. Once is nothing: headphones get
    /// another format when their microphone is turned on. So only the time without any sound counts, however often it started over.
    private func expectSound(after before: Int) {
        guard picked?.isAskedFor == true else { return }
        queue.asyncAfter(deadline: .now() + patience) { [weak self] in
            guard let self, !isStopped, picked?.isAskedFor == true, report.withLock({ $0.beginnings }) == before else { return }
            hasGivenUpOnChosen = true
            open()
        }
    }

    private func startEngine() throws {
        picked = pick.find(mayChoose: !hasGivenUpOnChosen)
        let source = makeSource()
        if let picked, picked.isAskedFor { try source.use(picked.device) }
        // Without a usable input, installing a tap raises an exception that Swift cannot catch.
        let formats = source.formats
        guard let picked, [formats.hardware, formats.node].allSatisfy({ $0.sampleRate > 0 && $0.channelCount > 0 }) else {
            throw DictationError.noMicrophone
        }
        let latency = Double(InputDevice.latency(of: picked.device)) / formats.hardware.sampleRate
        self.source = source
        changes = source.watch { [weak self] in self?.rebuildSoon() }

        var converter: AVAudioConverter?, band: VoiceBand?
        // The node of a microphone that was asked for can still have the format of the other one.
        source.tap(frames: Self.tapFrames, format: picked.isAskedFor ? formats.hardware : nil) { [weak self] buffer, time in
            self?.receive(buffer, until: Self.end(of: buffer, at: time, latency: latency), converter: &converter, band: &band)
        }
        guard !isStopped else { return }  // released already, so do not light the microphone indicator
        try source.start()
    }

    private func close() {
        changes = nil
        guard let source else { return }
        source.stop()
        self.source = nil
        report.withLock { $0.isLive = false }
        DispatchQueue.main.async { self.onLive(false) }
    }

    /// The notification arrives on the engine's own queue, where tearing the engine down would deadlock. Waiting a
    /// moment also lets the new device settle.
    private func rebuildSoon() {
        queue.asyncAfter(deadline: .now() + Self.settleDelay) { [weak self] in
            guard let self, let source = self.source else { return }
            if !source.isRunning || !self.pick.isStillRight(self.picked?.device) { self.open() }
        }
    }

    private func receive(_ buffer: AVAudioPCMBuffer, until end: ContinuousClock.Instant, converter: inout AVAudioConverter?, band: inout VoiceBand?) {
        guard !isStopped else { return }
        do {
            let levels = Self.channelLevels(of: buffer), converted = try convert(buffer, levels: levels, with: &converter)
            guard let heard = ownVoice.map({ $0.cleaned(converted, until: end) }) ?? (converted, end) else { return }
            onAudio(heard.buffer)
            let isFirst = report.withLock { report in
                guard !report.isLive else { return false }
                (report.isLive, report.hasAudio, report.beginnings) = (true, true, report.beginnings + 1)
                return true
            }
            let sound = ownVoice == nil
                ? SpeechEnd.Sound(level: Self.meterLevel(of: levels.max() ?? 0), decibels: Self.voiceLevel(of: buffer, in: &band), until: end)
                : SpeechEnd.Sound(level: Self.meterLevel(of: Self.channelLevels(of: heard.buffer).max() ?? 0), decibels: Self.voiceLevel(of: heard.buffer, in: &band), until: heard.until)
            DispatchQueue.main.async {
                if isFirst { self.onLive(true) }
                self.onSound(sound)
            }
        } catch {
            note(error)
        }
    }

    /// The recognizer is promised one format, so a device change must not alter what it receives.
    func convert(
        _ buffer: AVAudioPCMBuffer, levels: [Float], with converter: inout AVAudioConverter?
    ) throws -> AVAudioPCMBuffer {
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
            converter?.channelMap = [0]  // without this, interfaces with unlabeled channels convert to silence
        }
        converter.map { Self.followVoice(in: levels, with: $0) }
        let frames = Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate + Self.spareFrames
        guard let converter, let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: .init(frames))
        else { throw DictationError.audio("its audio format is not supported.") }
        var isConsumed = false
        var failure: NSError?
        converter.convert(to: converted, error: &failure) { _, status in
            status.pointee = isConsumed ? .noDataNow : .haveData
            defer { isConsumed = true }
            return isConsumed ? nil : buffer
        }
        if let failure { throw failure }
        return converted
    }

    /// On an audio interface the microphone can be on any input, and the first one may be silent.
    private static func followVoice(in levels: [Float], with converter: AVAudioConverter) {
        let current = converter.channelMap.first?.intValue ?? 0
        let channel = ChannelPicker.pick(from: levels, current: current)
        if channel != current { converter.channelMap = [NSNumber(value: channel)] }
    }

    private func note(_ error: Error) {
        let failure = error as? DictationError ?? .audio(error.localizedDescription)
        report.withLock { $0.error = failure }
    }
}
