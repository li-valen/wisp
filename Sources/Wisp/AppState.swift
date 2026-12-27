import AppKit
import Combine
import WispCore

/// Owns the conversation: hears the question, asks Claude about the screen, speaks the answer and points.
///
/// Everything runs on the main actor, and `replyTask` holds the one piece of work in flight. New work cancels it
/// first, so a cancelled task only has to check for cancellation after each `await` before it changes any state. That
/// includes sleeping, which can end normally although the cancellation came first.
@MainActor
final class AppState: ObservableObject {
    enum Phase: Equatable {
        case idle
        case listening
        case thinking
        case speaking
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published var model: ClaudeModel {
        didSet { UserDefaults.standard.set(model.rawValue, forKey: Self.modelDefaultsKey) }
    }
    @Published private(set) var keyStatus: KeyStatus = .missing
    @Published private(set) var lastReply = ""
    /// Whether Control+Option is being watched, and if not, why.
    @Published private(set) var shortcut: HotkeyGate.Status = .notAllowed

    let permissions = Permissions()
    let dictation = Dictation()
    let speaker = Speaker()

    /// Called with the place on the desktop that the companion is about to point at.
    var onPoint: ((CGPoint) -> Void)?
    /// Setup is only watched while the panel shows it.
    var isPanelOpen = false {
        didSet { refreshSetup() }
    }

    var hasKey: Bool { keyStatus != .missing }
    /// Typing a question needs less than speaking one.
    var canAsk: Bool { hasKey && permissions.screen }
    var isSetUp: Bool { keyStatus == .saved && permissions.allGranted }

    private static let modelDefaultsKey = "model"

    private enum Timing {
        /// Control+Option also starts other apps' shortcuts, so a quick tap is not treated as a question.
        static let shortestQuestion: Duration = .milliseconds(350)
        static let speechPoll: Duration = .milliseconds(150)
        /// Quiet polls in a row that mean the voice is done, not between sentences or about to start.
        static let quietPolls = 4
        static let pointLinger: Duration = .milliseconds(2500)
        static let setupPoll: Duration = .seconds(2)
    }

    /// Control+Option being held. The microphone is open for exactly as long as this exists.
    private struct Press {
        let startedAt: ContinuousClock.Instant
        /// Reported when the keys are let go, because until then this may be another app's shortcut.
        let problem: Problem?
        /// Ends the answer that was still running when the keys went down, once the hold is long enough for a question.
        let takeover: Task<Void, Never>?
    }

    private let savedKey = SavedKey()
    private let gate = HotkeyGate()
    private let client = ClaudeClient()
    private var overlay: Overlay?
    private var conversation = Conversation()
    /// The answer that is arriving now.
    private var draft: ReplyDraft?
    private var press: Press?
    private var isTranscribing = false
    private var shownProblem: Problem?
    private var replyTask: Task<Void, Never>?
    private var setupTask: Task<Void, Never>?
    private var permissionChanges: AnyCancellable?

    init() {
        let saved = UserDefaults.standard.string(forKey: Self.modelDefaultsKey)
        model = saved.flatMap(ClaudeModel.init(rawValue:)) ?? .opus
    }

    // MARK: - Lifecycle

    func start() {
        guard overlay == nil else { return }
        gate.hotkey.onPress = { [weak self] in self?.beginListening() }
        gate.hotkey.onRelease = { [weak self] in self?.finishListening() }
        gate.hotkey.onInterrupt = { [weak self] in self?.abandonListening() }
        gate.onLock = { [weak self] in self?.cancel() }
        savedKey.$status.assign(to: &$keyStatus)
        gate.$status.assign(to: &$shortcut)
        gate.open()
        // The shortcut starts working together with its permission. The rest needs the new value, which is stored later.
        permissionChanges = permissions.objectWillChange.sink { [weak self] in
            self?.gate.refresh()
            DispatchQueue.main.async { self?.checkSetup() }
        }

        let overlay = Overlay(state: self)
        self.overlay = overlay
        overlay.show()
        loadKeyStatus()
        refreshSetup()
    }

    /// Re-reads the permissions, never prompting. While the panel is open it keeps checking until setup is complete, so
    /// the shortcut starts working as soon as the user turns the last switch on in System Settings.
    func refreshSetup() {
        checkSetup()
        guard isPanelOpen, setupTask == nil, !isShortcutUsable else { return }
        setupTask = Task {
            while isPanelOpen, !isShortcutUsable {
                do { try await Task.sleep(for: Timing.setupPoll) } catch { break }
                checkSetup()
            }
            setupTask = nil
        }
    }

    private var isShortcutUsable: Bool { permissions.allGranted && shortcut == .ready }

    private func checkSetup() {
        permissions.refresh()
        gate.refresh()
        // A message about a missing permission must not outlive the gap it describes.
        guard case .failed = phase, let purpose = shownProblem?.blocks, setupProblem(for: purpose) == nil else { return }
        phase = .idle
    }

    // MARK: - Asking

    /// Asks a typed question about what is on screen.
    func ask(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty else { return }
        stopEverything()
        refreshSetup()
        if let problem = setupProblem(for: .typing) { return fail(problem) }
        phase = .thinking
        run { [self] in try await respond(to: question, on: try await captureScreens()) }
    }

    /// Stops listening, thinking, speaking and pointing.
    func cancel() {
        stopEverything()
        phase = .idle
    }

    /// Forgets every question and answer. An answer that is still coming was built on them, so it is stopped too.
    func clearHistory() {
        if phase == .thinking || phase == .speaking { cancel() }
        conversation = Conversation()
        lastReply = ""
    }

    /// Opens the microphone at once, so that no word is lost. An answer that is still running only pauses, because until
    /// the keys have been down for a moment this may be a shortcut for another app.
    private func beginListening() {
        let isAnswering = (phase == .thinking || phase == .speaking) && !isTranscribing
        if isAnswering { speaker.pause() } else { cancel() }
        refreshSetup()
        let problem = setupProblem(for: .speaking) ?? openMicrophone()
        let takeover = isAnswering && problem == nil ? Task {
            do { try await pause(for: Timing.shortestQuestion) } catch { return }  // let go, or interrupted
            takeOver()
        } : nil
        press = Press(startedAt: .now, problem: problem, takeover: takeover)
        if problem == nil, !isAnswering { phase = .listening }
    }

    private func openMicrophone() -> Problem? {
        do {
            try dictation.start()
            return nil
        } catch {
            return Problem(error.localizedDescription)
        }
    }

    private func takeOver() {
        stopReply()
        phase = .listening
    }

    private func finishListening() {
        guard let press else { return }  // stopped while the keys were down
        guard press.startedAt.duration(to: .now) >= Timing.shortestQuestion else { return abandonListening() }
        endPress()
        stopReply()
        if let problem = press.problem { return fail(problem) }
        phase = .thinking
        isTranscribing = true
        run { [self] in
            // The pictures are taken now, not when the words are ready: by then the user may be somewhere else. They
            // are dropped if there turns out to be no question.
            async let screens = captureScreens()
            let transcript = try await dictation.finish()
            try Task.checkCancellation()
            isTranscribing = false
            let question = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !question.isEmpty else {
                return fail("Wisp did not hear any words. Keep both keys down while you talk.")
            }
            try await respond(to: question, on: try await screens)
        }
    }

    /// The keys were not held for a question after all. What was heard is thrown away, and a paused answer goes on.
    private func abandonListening() {
        guard press != nil else { return }
        endPress()
        dictation.cancel()
        speaker.resume()
        if phase == .listening { phase = .idle }
    }

    private func endPress() {
        press?.takeover?.cancel()
        press = nil
    }

    // MARK: - Answering

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        replyTask = Task {
            do {
                // It may have been cancelled before it began, and what it would work on may belong to newer work by now.
                try Task.checkCancellation()
                try await work()
            } catch {
                // A cancelled task no longer owns the phase: whatever cancelled it has already set a new one.
                guard !Task.isCancelled else { return }
                if error is CancellationError { return cancel() }
                if error as? ClaudeError == .refused { draft = nil }  // what was said until then is withdrawn
                keepInterruptedReply()
                let isUnseen = error as? ScreenCaptureError == .permissionNeeded
                fail(Problem(error.localizedDescription, blocks: isUnseen ? .typing : nil))
            }
        }
    }

    private func captureScreens() async throws -> [CapturedScreen] {
        do {
            let screens = try await ScreenCapture.all()
            permissions.pictureAttempted(isAllowed: true)
            return screens
        } catch ScreenCaptureError.permissionNeeded {
            permissions.pictureAttempted(isAllowed: false)
            throw ScreenCaptureError.permissionNeeded
        }
    }

    private func respond(to question: String, on screens: [CapturedScreen]) async throws {
        try Task.checkCancellation()
        let request = try ClaudeRequestBuilder.urlRequest(
            apiKey: try savedKey.read(), model: model, system: WispPrompt.system, history: conversation.exchanges,
            images: screens.map(\.image), prompt: question
        )
        let reply = PointTagParser.parse(try await streamAndSpeak(request, answering: question))
        let answer = reply.spoken.isEmpty ? (reply.target?.label ?? "") : reply.spoken
        guard !answer.isEmpty else { throw ClaudeError.emptyReply }
        if reply.spoken.isEmpty { say(answer) }

        draft = nil
        remember(Exchange(user: question, assistant: answer))
        if let target = reply.target { point(at: target, on: screens) }
        try await waitForSpeechToEnd()
        phase = .idle
        guard reply.target != nil else { return }
        try await pause(for: Timing.pointLinger)
        overlay?.returnHome()
    }

    /// Speaks each sentence as soon as it is complete and returns the whole reply, tag included.
    private func streamAndSpeak(_ request: URLRequest, answering question: String) async throws -> String {
        var reply = ReplyDraft(question: question)
        for try await delta in client.stream(request) {
            try Task.checkCancellation()
            let (next, sentences) = reply.appending(delta)
            reply = next
            draft = next
            sentences.forEach(say)
        }
        // A cancelled AsyncThrowingStream ends quietly, so a cut-off reply would look complete without this check.
        try Task.checkCancellation()
        reply.finish().forEach(say)
        return reply.text
    }

    private func say(_ sentence: String) {
        if phase != .speaking { phase = .speaking }
        speaker.enqueue(sentence)
    }

    private func waitForSpeechToEnd() async throws {
        var quiet = 0
        while quiet < Timing.quietPolls {
            try await pause(for: Timing.speechPoll)
            quiet = speaker.isSpeaking ? 0 : quiet + 1
        }
    }

    /// Sleeps, and throws if the task was cancelled by the time it wakes up.
    private func pause(for duration: Duration) async throws {
        try await Task.sleep(for: duration)
        try Task.checkCancellation()
    }

    private func remember(_ exchange: Exchange) {
        lastReply = exchange.assistant
        conversation = conversation.adding(exchange)
    }

    /// Keeps the part of a cut-off answer that was spoken, so that "what do you mean by that?" still makes sense.
    private func keepInterruptedReply() {
        if let heard = draft?.interrupted { remember(heard) }
        draft = nil
    }

    /// Uses the screen Claude named, or the one with the pointer when it named none. A screen that does not exist, or
    /// that was unplugged or moved since the picture, gets no pointing at all: a guess would label the wrong thing.
    private func point(at target: PointTarget, on screens: [CapturedScreen]) {
        guard let screen = screen(for: target, in: screens),
              NSScreen.screens.contains(where: { $0.frame == screen.displayFrame }) else { return }
        let destination = CoordinateMapper.globalPoint(
            x: target.x, y: target.y, image: screen.image.size, displayFrame: screen.displayFrame
        )
        onPoint?(destination)
        overlay?.fly(to: destination, label: target.label)
    }

    private func screen(for target: PointTarget, in screens: [CapturedScreen]) -> CapturedScreen? {
        guard let number = target.screen else { return screens.first(where: \.hasCursor) ?? screens.first }
        return screens.indices.contains(number - 1) ? screens[number - 1] : nil
    }

    // MARK: - Stopping and failing

    private func stopEverything() {
        endPress()
        dictation.cancel()
        stopReply()
    }

    private func stopReply() {
        replyTask?.cancel()
        replyTask = nil
        isTranscribing = false
        keepInterruptedReply()
        speaker.stop()
        overlay?.returnHome()
    }

    func fail(_ message: String) {
        fail(Problem(message))
    }

    private func fail(_ problem: Problem) {
        speaker.stop()
        overlay?.returnHome()
        shownProblem = problem
        phase = .failed(problem.message)
        Announcer.announce(problem.message)
    }

    private func setupProblem(for purpose: Problem.Purpose) -> Problem? {
        Problem.missingSetup(for: purpose, hasKey: hasKey, permissions: permissions)
    }

    // MARK: - API key

    /// Stores the key in the Keychain. `keyStatus` tells whether it worked, and `phase` carries the reason if not.
    func saveKey(_ key: String) {
        do {
            try savedKey.save(key)
            if case .failed = phase { phase = .idle }
        } catch {
            fail(error.localizedDescription)
        }
    }

    func removeKey() {
        cancel()
        do { try savedKey.remove() } catch { fail(error.localizedDescription) }
    }

    private func loadKeyStatus() {
        do {
            _ = try savedKey.read()
        } catch {
            if error as? ClaudeError != .missingKey { fail(error.localizedDescription) }
        }
    }
}
