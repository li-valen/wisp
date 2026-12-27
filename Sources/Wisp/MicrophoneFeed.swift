import AVFoundation
import Accelerate
import Combine
import CoreAudio
import WispCore
import os

/// Runs the audio engine on its own queue, because starting one can block for a second with a Bluetooth microphone.
/// Rebuilds the engine when the input device changes, and finds the input that carries the voice.
final class MicrophoneFeed: @unchecked Sendable {
    typealias AudioHandler = @Sendable (AVAudioPCMBuffer) -> Void
    typealias LevelHandler = @MainActor (Double) -> Void
    typealias LiveHandler = @MainActor (Bool) -> Void

    struct Report: Equatable {
        /// `isLive` means sound is arriving now, `hasAudio` that some has arrived at all.
        var isStopped = false, isLive = false, hasAudio = false
        var error: DictationError?
    }

    private static let tapFrames: AVAudioFrameCount = 2048
    private static let spareFrames = 64.0
    private static let settleDelay: TimeInterval = 0.25
    private static let maximumFailures = 10
    private static let quiet = -50.0, loud = -12.0  // decibels

    private let format: AVAudioFormat
    private let onAudio: AudioHandler
    private let onLevel: LevelHandler
    private let onLive: LiveHandler
    private let report = OSAllocatedUnfairLock(initialState: Report())
    private let queue = DispatchQueue(label: "com.valen.wisp.microphone", qos: .userInitiated)

    // Used only on `queue`.
    private var engine: AVAudioEngine?
    private var changes: AnyCancellable?
    private var device: AudioDeviceID?
    private var failures = 0
    private var isStopped: Bool { report.withLock { $0.isStopped } }

    /// `onLive` tells when sound starts to arrive and when it stops, because an engine can take a second to start.
    init(
        format: AVAudioFormat, onAudio: @escaping AudioHandler, onLevel: @escaping LevelHandler,
        onLive: @escaping LiveHandler
    ) {
        self.format = format
        self.onAudio = onAudio
        self.onLevel = onLevel
        self.onLive = onLive
    }

    /// The system's current input device. Reading it needs no permission.
    static var defaultDevice: AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(.init(kAudioObjectSystemObject), &address, 0, nil, &size, &device)
        return status == noErr && device != kAudioObjectUnknown ? device : nil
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

    func start() {
        queue.async { self.open() }
    }

    /// Safe to call at any time and more than once. An engine that is still starting is closed as soon as it is up.
    func stop(completion: @escaping @MainActor @Sendable (Report) -> Void = { _ in }) {
        report.withLock { $0.isStopped = true }
        queue.async {
            self.close()
            let final = self.report.withLock { $0 }
            DispatchQueue.main.async { completion(final) }
        }
    }

    private func open() {
        guard !isStopped else { return }
        close()
        do {
            try startEngine()
            failures = 0
            report.withLock { $0.error = nil }
        } catch {
            close()
            note(error)
            failures += 1
            guard failures < Self.maximumFailures else { return }
            queue.asyncAfter(deadline: .now() + Self.settleDelay) { self.open() }
        }
    }

    private func startEngine() throws {
        device = Self.defaultDevice
        let engine = AVAudioEngine()
        let input = engine.inputNode
        // Without a usable input, installing a tap raises an exception that Swift cannot catch.
        let formats = [input.inputFormat(forBus: 0), input.outputFormat(forBus: 0)]
        guard device != nil, formats.allSatisfy({ $0.sampleRate > 0 && $0.channelCount > 0 }) else {
            throw DictationError.noMicrophone
        }
        self.engine = engine
        changes = NotificationCenter.default.publisher(for: .AVAudioEngineConfigurationChange, object: engine)
            .sink { [weak self] _ in self?.rebuildSoon() }

        var converter: AVAudioConverter?
        input.installTap(onBus: 0, bufferSize: Self.tapFrames, format: nil) { [weak self] buffer, _ in
            self?.receive(buffer, converter: &converter)
        }
        engine.prepare()
        guard !isStopped else { return }  // released already, so do not light the microphone indicator
        try engine.start()
    }

    private func close() {
        changes = nil
        guard let engine else { return }
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.engine = nil
        report.withLock { $0.isLive = false }
        DispatchQueue.main.async {
            self.onLevel(0)
            self.onLive(false)
        }
    }

    /// The notification arrives on the engine's own queue, where tearing the engine down would deadlock. Waiting a
    /// moment also lets the new device settle.
    private func rebuildSoon() {
        queue.asyncAfter(deadline: .now() + Self.settleDelay) { [weak self] in
            guard let self, let engine = self.engine else { return }
            if !engine.isRunning || self.device != Self.defaultDevice { self.open() }
        }
    }

    private func receive(_ buffer: AVAudioPCMBuffer, converter: inout AVAudioConverter?) {
        guard !isStopped else { return }
        do {
            let levels = Self.channelLevels(of: buffer)
            onAudio(try convert(buffer, levels: levels, with: &converter))
            let isFirst = report.withLock { report in
                defer { (report.isLive, report.hasAudio) = (true, true) }
                return !report.isLive
            }
            let level = Self.meterLevel(of: levels.max() ?? 0)
            DispatchQueue.main.async {
                if isFirst { self.onLive(true) }
                self.onLevel(level)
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
