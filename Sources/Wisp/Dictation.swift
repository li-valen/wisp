import AVFoundation
import Accelerate
import Combine
import CoreAudio
import Speech
import os

enum DictationError: LocalizedError, Equatable {
    case microphoneNotAllowed, speechNotAllowed, noMicrophone, recognizerUnavailable, dictationDisabled, timedOut
    case audio(String), recognition(String)

    var errorDescription: String? {
        switch self {
        case .microphoneNotAllowed: "Wisp needs the microphone to hear you. Allow it from the Wisp menu."
        case .speechNotAllowed: "Wisp needs speech recognition to understand you. Allow it from the Wisp menu."
        case .noMicrophone: "No microphone found. Connect one, or choose it in System Settings under Sound."
        case .recognizerUnavailable: "Speech recognition is not available for your language right now."
        case .dictationDisabled: "Speech recognition is off. Turn on Dictation in System Settings under Keyboard."
        case .timedOut: "That took too long to understand. Please try again."
        case .audio(let detail): "The microphone did not work: \(detail)"
        case .recognition(let detail): "Speech recognition failed: \(detail)"
        }
    }

    /// Returns nil when the recognizer only reports that nobody spoke. Apple does not document these codes.
    static func from(recognition error: Error) -> DictationError? {
        let error = error as NSError
        switch (error.domain, error.code) {
        case ("kAFAssistantErrorDomain", 1110): return nil
        case ("kLSRErrorDomain", 201): return .dictationDisabled
        default: return .recognition(error.localizedDescription)
        }
    }
}

/// The words heard so far. After a pause the recognizer can start over with an empty text, so finished stretches are
/// kept apart from the one that is still changing.
struct Transcript: Equatable {
    private static let shortestRestart = 8  // letters; shorter texts are still being revised
    private var settled = "", current = ""

    var text: String {
        [settled, current].filter { !$0.isEmpty }.joined(separator: " ")
    }

    func hearing(_ heard: String) -> Transcript {
        let heard = heard.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = Self.letters(heard), old = Self.letters(current), kept = Self.letters(settled)
        if new.isEmpty || kept.hasSuffix(new) { return self }
        if !kept.isEmpty, new.hasPrefix(kept) { return Transcript(settled: "", current: heard) }
        let startsOver = old.count >= Self.shortestRestart && new.count * 2 <= old.count && new.first != old.first
        return Transcript(settled: startsOver ? text : settled, current: heard)
    }

    func settling() -> Transcript {
        Transcript(settled: text, current: "")
    }

    private static func letters(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}

/// Runs the audio engine on its own queue, because starting one can block for a second with a Bluetooth microphone.
/// Rebuilds the engine when the input device changes.
final class MicrophoneFeed: @unchecked Sendable {
    typealias AudioHandler = @Sendable (AVAudioPCMBuffer) -> Void
    typealias LevelHandler = @MainActor (Double) -> Void

    struct Report: Equatable {
        var isStopped = false, hasAudio = false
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
    private let report = OSAllocatedUnfairLock(initialState: Report())
    private let queue = DispatchQueue(label: "com.valen.wisp.microphone", qos: .userInitiated)

    // Used only on `queue`.
    private var engine: AVAudioEngine?
    private var changes: AnyCancellable?
    private var device: AudioDeviceID?
    private var failures = 0
    private var isStopped: Bool { report.withLock { $0.isStopped } }

    init(format: AVAudioFormat, onAudio: @escaping AudioHandler, onLevel: @escaping LevelHandler) {
        self.format = format
        self.onAudio = onAudio
        self.onLevel = onLevel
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

    /// Loudness from 0 to 1 on a decibel scale, so normal speech moves it clearly.
    static func level(of buffer: AVAudioPCMBuffer) -> Double {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let loudness = vDSP.rootMeanSquare(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength)))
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
        DispatchQueue.main.async { self.onLevel(0) }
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
            onAudio(try convert(buffer, with: &converter))
            report.withLock { $0.hasAudio = true }
            let level = Self.level(of: buffer)
            DispatchQueue.main.async { self.onLevel(level) }
        } catch {
            note(error)
        }
    }

    /// The recognizer is promised one format, so a device change must not alter what it receives.
    func convert(_ buffer: AVAudioPCMBuffer, with converter: inout AVAudioConverter?) throws -> AVAudioPCMBuffer {
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
            converter?.channelMap = [0]  // without this, interfaces with unlabeled channels convert to silence
        }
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

    private func note(_ error: Error) {
        let failure = error as? DictationError ?? .audio(error.localizedDescription)
        report.withLock { $0.error = failure }
    }
}

/// One press of the hotkey, from the first sound to the transcript. It ends exactly once.
@MainActor
private final class DictationSession {
    private static let shortestHold: Duration = .milliseconds(250)
    private static let tail: TimeInterval = 0.15  // people let go while still finishing the last word
    private static let deadline: TimeInterval = 2.2  // leaves room below the promised 2.5 s
    private static let maximumTasks = 30

    private let recognizer: SFSpeechRecognizer
    private let onLevel: MicrophoneFeed.LevelHandler
    private let startedAt = ContinuousClock.now
    private let request = OSAllocatedUnfairLock<SFSpeechAudioBufferRecognitionRequest?>(uncheckedState: nil)
    private var microphone: MicrophoneFeed?
    private var microphoneReport: MicrophoneFeed.Report?
    private var task: SFSpeechRecognitionTask?
    private var taskNumber = 0
    private var hasTaskEnded = false
    private var recognitionError: DictationError?
    private var transcript = Transcript()
    private var isFinishing = false
    private var outcome: Result<String, Error>?
    private var waiters: [CheckedContinuation<String, Error>] = []

    init(recognizer: SFSpeechRecognizer, onLevel: @escaping MicrophoneFeed.LevelHandler) {
        self.recognizer = recognizer
        self.onLevel = onLevel
    }

    func begin() {
        let feed = MicrophoneFeed(
            format: recognize().nativeAudioFormat,
            onAudio: { [request] buffer in request.withLockUnchecked { $0?.append(buffer) } },
            onLevel: { [weak self] level in
                if let self, !self.isFinishing, self.outcome == nil { self.onLevel(level) }
            })
        microphone = feed
        feed.start()
    }

    func finish() async throws -> String {
        if !isFinishing { wrapUp() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { waiter in
                if let outcome { waiter.resume(with: outcome) } else { waiters += [waiter] }
            }
        } onCancel: {
            Task { @MainActor in self.end(.failure(CancellationError())) }
        }
    }

    func end(_ result: Result<String, Error>) {
        guard outcome == nil else { return }
        outcome = result
        microphone?.stop()
        task?.cancel()
        request.withLockUnchecked { $0 = nil }
        waiters.forEach { $0.resume(with: result) }
        waiters = []
    }

    private func recognize() -> SFSpeechAudioBufferRecognitionRequest {
        let next = SFSpeechAudioBufferRecognitionRequest()
        next.taskHint = .dictation
        next.addsPunctuation = true
        next.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        taskNumber += 1
        hasTaskEnded = false
        request.withLockUnchecked { $0 = next }
        // The recognizer calls back on the main queue unless told otherwise.
        task = recognizer.recognitionTask(with: next) { [weak self, taskNumber] result, error in
            self?.receive(result, error, from: taskNumber)
        }
        return next
    }

    private func receive(_ result: SFSpeechRecognitionResult?, _ error: Error?, from number: Int) {
        guard number == taskNumber, !hasTaskEnded, outcome == nil else { return }
        let isFinal = result?.isFinal ?? false
        if let result {
            let heard = transcript.hearing(result.bestTranscription.formattedString)
            transcript = isFinal || result.speechRecognitionMetadata != nil ? heard.settling() : heard
        }
        guard isFinal || error != nil else { return }
        hasTaskEnded = true
        recognitionError = error.flatMap(DictationError.from(recognition:))
        if isFinishing { return endIfComplete() }
        // The recognizer gave up during a pause or at its time limit while the keys are still held, so keep listening.
        guard recognitionError == nil || !transcript.text.isEmpty, taskNumber < Self.maximumTasks else { return }
        transcript = transcript.settling()
        _ = recognize()
    }

    private func wrapUp() {
        isFinishing = true
        guard startedAt.duration(to: .now) >= Self.shortestHold else { return end(.success("")) }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.tail) { [weak self] in
            self?.microphone?.stop { [weak self] in self?.microphoneClosed($0) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.deadline) { [weak self] in
            guard let heard = self?.transcript.text else { return }
            self?.end(heard.isEmpty ? .failure(DictationError.timedOut) : .success(heard))
        }
    }

    private func microphoneClosed(_ report: MicrophoneFeed.Report) {
        microphoneReport = report
        if !report.hasAudio { return end(report.error.map { .failure($0) } ?? .success("")) }
        request.withLockUnchecked { $0?.endAudio() }
        endIfComplete()
    }

    private func endIfComplete() {
        guard hasTaskEnded, let microphoneReport else { return }
        let error = transcript.text.isEmpty ? recognitionError ?? microphoneReport.error : nil
        end(error.map { .failure($0) } ?? .success(transcript.text))
    }
}

/// Listens while the hotkey is held and returns what was said.
///
/// `finish()` returns "" when nothing was said, including after a quick tap, and throws `CancellationError` if
/// `cancel()` or another `start()` replaces it while it waits.
@MainActor
final class Dictation: ObservableObject {
    private static let decay = 0.6
    /// Loudness of the voice from 0 to 1, for drawing.
    @Published private(set) var level: Double = 0

    private var session: DictationSession?
    private var recognizer: SFSpeechRecognizer?

    /// Checks everything that can be checked at once, then opens the microphone in the background. Problems found later
    /// are thrown by `finish()`. Never prompts for permission.
    func start() throws {
        cancel()
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw DictationError.microphoneNotAllowed
        }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { throw DictationError.speechNotAllowed }
        guard MicrophoneFeed.defaultDevice != nil else { throw DictationError.noMicrophone }
        recognizer = recognizer ?? Self.makeRecognizer()
        guard let recognizer, recognizer.supportsOnDeviceRecognition || recognizer.isAvailable else {
            throw DictationError.recognizerUnavailable
        }
        let started = DictationSession(recognizer: recognizer) { [weak self] loudness in
            guard let self else { return }
            // Rises at once and falls gently, but a microphone that is gone or muted reads as silence.
            self.level = loudness > 0 ? max(loudness, self.level * Self.decay) : 0
        }
        session = started
        started.begin()
    }

    func finish() async throws -> String {
        guard let finishing = session else { return "" }
        level = 0
        defer { if session === finishing { session = nil } }
        return try await finishing.finish()
    }

    func cancel() {
        session?.end(.failure(CancellationError()))
        session = nil
        level = 0
    }

    /// Prefers a language that is recognized on this Mac. Apple's servers are used only when there is none.
    private static func makeRecognizer() -> SFSpeechRecognizer? {
        let locales = [Locale.current] + Locale.preferredLanguages.prefix(1).map(Locale.init(identifier:))
        let options = locales.compactMap(SFSpeechRecognizer.init(locale:))
        return options.first(where: \.supportsOnDeviceRecognition) ?? options.first ?? SFSpeechRecognizer()
    }
}
