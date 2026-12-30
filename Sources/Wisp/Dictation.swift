import AVFoundation
import Combine
import Foundation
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
final class DictationSession {
    private static let shortestHold: Duration = .milliseconds(250)
    private static let deadline: Duration = .milliseconds(2200)  // leaves room below the promised 2.5 s
    /// On top of that for a recognizer that is only slow when something is wrong, such as a model that macOS has to stand in for.
    private static let extraTime: Duration = .seconds(4)
    private static let maximumTasks = 30

    typealias MicrophoneMaker = @MainActor (AVAudioFormat, OpenMicrophone.Handlers) -> any Microphone

    private let ears: any Ears
    private let makeMicrophone: MicrophoneMaker
    private let onLevel: @MainActor (Double) -> Void
    private let onText: @MainActor (String, Bool) -> Void
    private let onSettled: @MainActor (String) -> Void
    private let onSpeech: @MainActor (SpeechEnd, SpeechEnd.Sound) -> Void
    private let onLive: MicrophoneFeed.LiveHandler
    private let startedAt = ContinuousClock.now
    /// Read by the audio thread for every buffer.
    private let recognition = OSAllocatedUnfairLock<(any Recognition)?>(uncheckedState: nil)
    private var microphone: (any Microphone)?
    private var microphoneReport: MicrophoneFeed.Report?
    private var taskNumber = 0
    private var hasTaskEnded = false
    private var recognitionError: DictationError?
    private var transcript = Transcript()
    private(set) var certainty: Double?
    private var settledText: String?
    private var speechEnd = SpeechEnd()
    /// Set once the keys are up.
    private var releasedAt: ContinuousClock.Instant?
    private var isMicrophoneClosing = false
    private var isOnDevice = false, isQuickInTheEnd = false
    /// Whether what was heard is a command that needs no more words.
    private var isWhole: (String) -> Bool = { _ in false }
    /// Waits for the text to settle.
    private var settling: Task<Void, Never>?
    private var outcome: Result<String, Error>?
    private var waiters: [CheckedContinuation<String, Error>] = []

    init(
        ears: any Ears, makeMicrophone: @escaping MicrophoneMaker, onLevel: @escaping @MainActor (Double) -> Void, onText: @escaping @MainActor (String, Bool) -> Void,
        onSettled: @escaping @MainActor (String) -> Void, onSpeech: @escaping @MainActor (SpeechEnd, SpeechEnd.Sound) -> Void, onLive: @escaping MicrophoneFeed.LiveHandler
    ) {
        self.onSpeech = onSpeech
        self.makeMicrophone = makeMicrophone
        self.ears = ears
        self.onLevel = onLevel
        self.onText = onText
        self.onSettled = onSettled
        self.onLive = onLive
    }

    var loudness: Double? { speechEnd.loudness }
    var isWordless: Bool { transcript.text.isEmpty }
    private var isFinishing: Bool { releasedAt != nil }
    private var isListening: Bool { !isFinishing && outcome == nil }

    func begin() throws {
        let feed = makeMicrophone(try recognize().format, OpenMicrophone.Handlers(
            onAudio: { [recognition] buffer in recognition.withLockUnchecked { $0?.append(buffer) } },
            onSound: { [weak self] in self?.hear($0) },
            onLive: { [weak self] isLive in
                if let self, self.isListening { self.onLive(isLive) }
            }))
        microphone = feed
        feed.start()
    }

    /// - Parameter isAllHere: The microphone belongs to somebody else by now, so nothing more comes.
    func finish(isAllHere: Bool = false, isWhole: @escaping (String) -> Bool) async throws -> String {
        self.isWhole = isWhole
        if !isFinishing { wrapUp() }
        if isAllHere { closeMicrophone() }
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
        settling?.cancel()
        microphone?.stop { _ in }
        let last = recognition.withLockUnchecked { current in
            defer { current = nil }
            return current
        }
        last?.cancel()
        waiters.forEach { $0.resume(with: result) }
        waiters = []
    }

    private func hear(_ sound: SpeechEnd.Sound) {
        guard outcome == nil else { return }
        speechEnd = speechEnd.hearing(sound, at: .now)
        guard !isFinishing else { return closeMicrophoneOnceHeard() }
        onLevel(sound.level)
        onSpeech(speechEnd, sound)
    }

    private func recognize() throws -> any Recognition {
        taskNumber += 1
        hasTaskEnded = false
        let next = try ears.recognize { [weak self, taskNumber] in self?.receive($0, from: taskNumber) }
        (isOnDevice, isQuickInTheEnd) = (next.isOnDevice, next.isQuickInTheEnd)
        recognition.withLockUnchecked { $0 = next }
        return next
    }

    private func receive(_ news: Heard, from number: Int) {
        guard number == taskNumber, !hasTaskEnded, outcome == nil else { return }
        if let text = news.text {
            certainty = news.certainty
            let before = transcript.text
            let heard = (news.isAll ? Transcript() : transcript).hearing(text)
            transcript = news.isFinal || news.endsStretch ? heard.settling() : heard
            if transcript.text != before {
                speechEnd = speechEnd.reading(at: .now)
                onText(transcript.text, isFinishing)
            }
            // Once for each text, also if the recognizer grows more certain of it.
            if news.isSettled, !isFinishing, settledText != transcript.text { onSettled(transcript.text) }
            settledText = news.isSettled ? transcript.text : nil
        }
        guard news.isFinal || news.error != nil else { return isFinishing ? endOnceSettled() : () }
        hasTaskEnded = true
        recognitionError = news.error.flatMap(DictationError.from(recognition:))
        if isFinishing { return endIfComplete() }
        // The recognizer gave up during a pause or at its time limit while the keys are still held, so keep listening.
        guard recognitionError == nil || !transcript.text.isEmpty, taskNumber < Self.maximumTasks else { return }
        transcript = transcript.settling()
        do {
            _ = try recognize()
        } catch {
            recognitionError = error as? DictationError ?? .recognition(error.localizedDescription)
        }
    }

    private func wrapUp() {
        releasedAt = .now
        guard startedAt.duration(to: .now) >= Self.shortestHold else { return end(.success("")) }
        closeMicrophoneOnceHeard()
        after(SpeechEnd.longestWait) { $0.closeMicrophone() }
        after(Self.deadline) { $0.runOutOfTime() }
    }

    private func runOutOfTime() {
        let heard = transcript.text
        // What was told while they talked lacks the last words then, and half a question can be another one. So it gets more time, and then nothing.
        if isQuickInTheEnd, microphoneReport != nil || !heard.isEmpty { return after(Self.extraTime) { $0.end(.failure(DictationError.timedOut)) } }
        // No report yet means that the microphone is still starting.
        let reason: DictationError = microphoneReport == nil ? .microphoneStarting : .timedOut
        end(heard.isEmpty ? .failure(reason) : .success(heard))
    }

    private func closeMicrophoneOnceHeard() {
        if let releasedAt, speechEnd.hasHeard(release: releasedAt) { closeMicrophone() }
    }

    private func closeMicrophone() {
        guard !isMicrophoneClosing else { return }
        isMicrophoneClosing = true
        microphone?.stop { [weak self] in self?.microphoneClosed($0) }
    }

    private func after(_ wait: Duration, _ work: @escaping @MainActor (DictationSession) -> Void) {
        Task { [weak self] in
            // Nobody cancels this task. A session that has ended by then ignores what the work does.
            try? await Task.sleep(for: wait)
            if let self { work(self) }
        }
    }

    /// Ends without waiting for the recognizer's final text, as soon as nothing more should be on its way. When the text
    /// takes a detour over the network, only the final text or the deadline can tell. One that comes at once is worth waiting for in any case.
    private func endOnceSettled() {
        guard isOnDevice, !isQuickInTheEnd, microphoneReport != nil else { return }
        settling?.cancel()
        settling = Task { [weak self] in
            // Sound that comes in meanwhile can move the time back, so it is looked up again after each sleep.
            while let time = self?.settlesAt, time > .now {
                do { try await Task.sleep(until: time, clock: .continuous) } catch { return }
            }
            guard let self, !Task.isCancelled, self.settlesAt != nil else { return }
            self.end(.success(self.transcript.text))
        }
    }

    private var settlesAt: SpeechEnd.Instant? { speechEnd.settlesAt(isWhole: isWhole(transcript.text)) }

    private func microphoneClosed(_ report: MicrophoneFeed.Report) {
        microphoneReport = report
        if !report.hasAudio { return end(.failure(report.error ?? .microphoneStarting)) }
        recognition.withLockUnchecked { $0?.endAudio() }
        endOnceSettled()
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
/// `finish()` returns as soon as the recognizer is done, or once its text has settled: see `SpeechEnd`. It returns "" when
/// nothing was said, including after a quick tap. It throws `.microphoneStarting` when the keys were let go before any sound
/// arrived. From then on only cancelling the task that waits for it ends it, so listening can start again meanwhile.
@MainActor
final class Dictation: ObservableObject {
    private static let decay = 0.6
    /// Loudness of the voice from 0 to 1, for drawing.
    @Published var level: Double = 0
    /// Whether sound is arriving. Starting a microphone can take a second, and words said before that are lost.
    @Published private(set) var isReady = false
    /// Called with all that was understood so far. Later words can change earlier ones. The last ones often come after the keys were let go,
    /// which is the second value: they belong to that question then, while the next one may be listened to already.
    var onText: ((String, _ isReleased: Bool) -> Void)?
    /// Called right after `onText`, or later, while the person still holds the keys but may well have said all that they want to say.
    var onSettled: ((String) -> Void)?
    /// Called with each piece of sound while the person talks: how long only the room was heard, or nil while it may be the voice.
    var onVoice: ((Duration?) -> Void)?
    /// Called right before that, with the sound itself.
    var onSound: ((SpeechEnd.Sound) -> Void)?

    let ears: any Ears
    /// The one that is listening. One that only waits for its text belongs to the call of `finish()`.
    var session: DictationSession?
    /// See Dictation+Open.swift.
    var onEverySound: ((SpeechEnd.Sound) -> Void)?
    var open: OpenMicrophone?, mayStayOpen = false, ownVoice: OwnVoice?

    init(ears: any Ears = SystemEars()) {
        self.ears = ears
    }

    /// Whether it listens now.
    var isListening: Bool { session != nil }
    /// How loud whoever talks is, on the scale of `level`. Nil as long as hardly anything was heard.
    var loudness: Double? { session?.loudness }

    /// Whether no word was understood yet of what is listened to now.
    var isWordless: Bool { session?.isWordless ?? true }

    /// How sure the recognizer is of what it has told last, also of the final text. Nil if it does not say.
    var certainty: Double? { session.map(\.certainty) ?? lastCertainty }
    private var lastCertainty: Double?

    /// What was chosen counts from the next `start()` on.
    func use(_ choice: EarChoice) { ears.use(choice) }

    /// Counts from the next `start()` on, too.
    func expect(_ words: [String]) { ears.expect(words) }

    /// What Wisp hears with by itself.
    var model: EarModel? { ears.model }

    /// Whether `onSettled` will be called when a text has settled.
    var tellsSettled: Bool { ears.tellsSettled }

    /// The language that is listened for, or nil if nobody knows.
    var language: Locale? { ears.language }

    /// Whether speech stays on this Mac, looked up anew.
    func way() -> SpeechWay? {
        ears.lookAgain()
        return ears.way()
    }

    /// Checks everything that can be checked at once, then opens the microphone in the background. Problems found later
    /// are thrown by `finish()`. Never prompts for permission.
    /// - Parameter start: From when on, if a microphone is open already: see `staysOpen()`.
    func start(from start: ContinuousClock.Instant = .now) throws {
        cancel()
        try ears.check()
        let started = DictationSession(
            ears: ears, makeMicrophone: { [weak self] in self?.microphone($0, $1, from: start) ?? Nothing() },
            onLevel: { [weak self] loudness in
                guard let self else { return }
                // Rises at once and falls gently, but a microphone that is muted reads as silence.
                self.level = loudness > 0 ? max(loudness, self.level * Self.decay) : 0
            },
            onText: { [weak self] in self?.onText?($0, $1) }, onSettled: { [weak self] in self?.onSettled?($0) },
            onSpeech: { [weak self] in
                self?.onSound?($1)
                self?.onVoice?($0.quiet(at: .now))
            },
            onLive: { [weak self] isLive in
                self?.isReady = isLive
                if !isLive { self?.level = 0 }
            })
        try started.begin()
        session = started
    }

    /// - Parameter isWhole: Whether that much of the text is a command that needs no more words. Then it is heard sooner.
    func finish(isWhole: @escaping (String) -> Bool = { _ in false }) async throws -> String {
        guard let finishing = session else { return "" }
        session = nil
        resetMeter()
        let text = try await finishing.finish(isWhole: isWhole)
        lastCertainty = finishing.certainty
        return text
    }

    /// The same for whoever listens on at once: call it, open the microphone again, and then wait for what it returns, which also says how sure the recognizer is.
    func handsOver() -> @MainActor () async throws -> (text: String, certainty: Double?) {
        guard let finishing = session else { return { ("", nil) } }
        session = nil
        resetMeter()
        return { (try await finishing.finish(isAllHere: true) { _ in false }, finishing.certainty) }
    }

    /// Stops listening and throws away what was heard since `start()`.
    func cancel() {
        session?.end(.failure(CancellationError()))
        session = nil
        resetMeter()
    }

    private func resetMeter() {
        level = 0
        isReady = false
    }
}
