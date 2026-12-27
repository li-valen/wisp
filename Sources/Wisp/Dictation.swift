import AVFoundation
import Combine
import Speech
import WispCore
import os

enum DictationError: LocalizedError, Equatable {
    case microphoneNotAllowed, speechNotAllowed, noMicrophone, microphoneStarting
    case recognizerUnavailable, dictationDisabled, timedOut
    case audio(String), recognition(String)

    var errorDescription: String? {
        switch self {
        case .microphoneNotAllowed: "Wisp needs the microphone to hear you. Allow it from the Wisp menu."
        case .speechNotAllowed: "Wisp needs speech recognition to understand you. Allow it from the Wisp menu."
        case .noMicrophone: "No microphone found. Connect one, or choose it in System Settings under Sound."
        case .microphoneStarting: "The microphone was still starting. Wait for the ring to turn solid, then talk."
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

/// One press of the hotkey, from the first sound to the transcript. It ends exactly once.
@MainActor
private final class DictationSession {
    private static let shortestHold: Duration = .milliseconds(250)
    private static let tail: TimeInterval = 0.15  // people let go while still finishing the last word
    private static let deadline: TimeInterval = 2.2  // leaves room below the promised 2.5 s
    private static let maximumTasks = 30

    private let recognizer: SFSpeechRecognizer
    private let onLevel: MicrophoneFeed.LevelHandler
    private let onLive: MicrophoneFeed.LiveHandler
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

    init(
        recognizer: SFSpeechRecognizer, onLevel: @escaping MicrophoneFeed.LevelHandler,
        onLive: @escaping MicrophoneFeed.LiveHandler
    ) {
        self.recognizer = recognizer
        self.onLevel = onLevel
        self.onLive = onLive
    }

    private var isListening: Bool { !isFinishing && outcome == nil }

    func begin() {
        let feed = MicrophoneFeed(
            format: recognize().nativeAudioFormat,
            onAudio: { [request] buffer in request.withLockUnchecked { $0?.append(buffer) } },
            onLevel: { [weak self] level in
                if let self, self.isListening { self.onLevel(level) }
            },
            onLive: { [weak self] isLive in
                if let self, self.isListening { self.onLive(isLive) }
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
            guard let self else { return }
            let heard = self.transcript.text
            // No report yet means that the microphone is still starting.
            let reason: DictationError = self.microphoneReport == nil ? .microphoneStarting : .timedOut
            self.end(heard.isEmpty ? .failure(reason) : .success(heard))
        }
    }

    private func microphoneClosed(_ report: MicrophoneFeed.Report) {
        microphoneReport = report
        if !report.hasAudio { return end(.failure(report.error ?? .microphoneStarting)) }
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
/// `finish()` returns "" when nothing was said, including after a quick tap. It throws `.microphoneStarting` when the keys
/// were let go before any sound arrived, and `CancellationError` if
/// `cancel()` or another `start()` replaces it while it waits.
@MainActor
final class Dictation: ObservableObject {
    private static let decay = 0.6
    /// Loudness of the voice from 0 to 1, for drawing.
    @Published private(set) var level: Double = 0
    /// Whether sound is arriving. Starting a microphone can take a second, and words said before that are lost.
    @Published private(set) var isReady = false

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
        let started = DictationSession(
            recognizer: recognizer,
            onLevel: { [weak self] loudness in
                guard let self else { return }
                // Rises at once and falls gently, but a microphone that is gone or muted reads as silence.
                self.level = loudness > 0 ? max(loudness, self.level * Self.decay) : 0
            },
            onLive: { [weak self] isLive in self?.isReady = isLive })
        session = started
        started.begin()
    }

    func finish() async throws -> String {
        guard let finishing = session else { return "" }
        resetMeter()
        defer { if session === finishing { session = nil } }
        return try await finishing.finish()
    }

    func cancel() {
        session?.end(.failure(CancellationError()))
        session = nil
        resetMeter()
    }

    private func resetMeter() {
        level = 0
        isReady = false
    }

    /// Takes the first of the user's languages that macOS can recognize, on this Mac if possible. A recognizer for
    /// another language is never a substitute: it would turn every question into nonsense.
    private static func makeRecognizer() -> SFSpeechRecognizer? {
        SpokenLanguage.recognitionLocales(preferred: Locale.preferredLanguages, current: .current).lazy
            .compactMap(recognizer(forOneOf:))
            .first
    }

    private static func recognizer(forOneOf locales: [Locale]) -> SFSpeechRecognizer? {
        let options = locales.compactMap { locale in
            SFSpeechRecognizer(locale: locale).flatMap { SpokenLanguage.isSameLanguage($0.locale, locale) ? $0 : nil }
        }
        return options.first(where: \.supportsOnDeviceRecognition) ?? options.first
    }
}
