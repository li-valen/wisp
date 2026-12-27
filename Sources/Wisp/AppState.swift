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
    @Published var phase: Phase = .idle  // set only here and in extensions of this class
    @Published var model: ClaudeModel {
        didSet { defaults.set(model.rawValue, forKey: Self.modelDefaultsKey) }
    }
    /// How Wisp reaches Claude, and whether that works.
    @Published private(set) var connection: ConnectionState
    @Published private(set) var lastReply = ""
    /// Whether Claude was asked anything since the last `clearHistory()`. A question that was stopped before its first word
    /// leaves no answer, but Claude Code still remembers it with its pictures.
    @Published private(set) var hasMemory = false
    /// Whether Control+Option is being watched, and if not, why.
    @Published private(set) var shortcut: HotkeyGate.Status = .notAllowed

    let permissions: Permissions
    let dictation: Dictation
    let speaker: Speaker
    let connector: Connector
    let drawings: Drawings
    let clipboard: Clipboard

    /// Called with a place on the desktop that is about to be pointed at or marked.
    var onPoint: ((CGPoint) -> Void)?
    /// Called when Control+Option was tapped twice.
    var onDoublePress: (() -> Void)?
    /// Called when Control+Option has been down for long enough to be a question.
    var onHold: (() -> Void)?
    /// Called at each step of a question, for the speed bench.
    var onMilestone: ((Milestone) -> Void)?
    /// Setup is only watched while the panel shows it.
    var isPanelOpen = false {
        didSet { refreshSetup() }
    }

    private static let modelDefaultsKey = "model"

    private let camera: Camera
    let defaults: UserDefaults
    private let gate = HotkeyGate()
    private var overlay: Overlay?
    private var drawingWindows: DrawingWindows?
    private var conversation = Conversation()
    /// The answer that is arriving now.
    private var draft: ReplyDraft?
    private let cues: any CuePlaying
    private var press: Press?
    private var taps = DoublePress()
    private var isShutDown = false
    private var shownProblem: Problem?
    private var replyTask: Task<Void, Never>?
    private var setupTask: Task<Void, Never>?
    private var setupChanges: AnyCancellable?

    init(connector: Connector, senses: Senses? = nil, defaults: UserDefaults = .standard) {
        let senses = senses ?? Senses()
        (permissions, dictation, speaker) = (senses.permissions, senses.dictation, senses.speaker)
        (camera, cues, drawings, clipboard) = (senses.camera, senses.cues, senses.drawings, senses.clipboard)
        self.connector = connector
        self.defaults = defaults
        connection = connector.state
        model = ClaudeModel(saved: defaults.string(forKey: Self.modelDefaultsKey))
        connector.$state.assign(to: &$connection)
    }

    // MARK: - Lifecycle

    func start() {
        guard overlay == nil else { return }
        gate.hotkey.onPress = { [weak self] in self?.beginListening() }
        gate.hotkey.onRelease = { [weak self] in self?.finishListening() }
        gate.hotkey.onInterrupt = { [weak self] in self?.abandonListening() }
        gate.onLock = { [weak self] in self?.cancel() }
        gate.$status.assign(to: &$shortcut)
        gate.open()
        // The shortcut starts working together with its permission. The rest needs the new value, which is stored later.
        setupChanges = permissions.objectWillChange.merge(with: connector.objectWillChange).sink { [weak self] in
            self?.gate.refresh()
            DispatchQueue.main.async { self?.checkSetup() }
        }

        let overlay = Overlay(state: self)
        self.overlay = overlay
        overlay.show()
        drawingWindows = DrawingWindows(drawings)
        // With the plan on, a key that cannot be read is only mentioned next to the key itself.
        do { try connector.loadKey() } catch { if connection.kind == .apiKey { fail(error.localizedDescription) } }
        refreshSetup()
        Task { getReady() }  // once the menu bar icon is there
    }

    /// Stops everything, including what runs outside Wisp. Call it before quitting: nothing can be asked from then on.
    func shutdown() async {
        isShutDown = true
        gate.close()
        cancel()
        speaker.shutdown()
        await connector.shutdown()
    }

    /// Re-reads the permissions, never prompting. While the panel is open it keeps checking until setup is complete, so
    /// the shortcut starts working as soon as the user turns the last switch on in System Settings.
    func refreshSetup() {
        guard !isShutDown else { return }
        checkSetup()
        connector.refreshPlan()
        guard isPanelOpen, setupTask == nil, !isShortcutUsable else { return }
        setupTask = Task {
            while isPanelOpen, !isShortcutUsable {
                do { try await Task.sleep(for: Timing.setupPoll) } catch { break }
                checkSetup()
            }
            setupTask = nil
        }
    }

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
        guard !question.isEmpty, !isShutDown else { return }
        stopEverything()
        if let words = answerAboutLaTeX(to: question) { return run { [self] in try await tell(words, answering: question) } }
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
        hasMemory = false
        drawings.forget()
        connector.resetConversation()
    }

    /// Opens the microphone at once, so that no word is lost. An answer that is still running only pauses, because until
    /// the keys have been down for a moment this may be a shortcut for another app. That includes a question that was asked
    /// just now and is still being turned into text.
    func beginListening() {
        guard !isShutDown else { return }
        let isAnswering = phase == .thinking || phase == .speaking
        if isAnswering { speaker.pause() } else { cancel() }
        refreshSetup()
        let problem = setupProblem(for: .speaking) ?? openMicrophone()
        let takeover = problem == nil ? Task {
            do { try await pause(for: Timing.shortestQuestion) } catch { return }  // let go, or interrupted
            if isAnswering { takeOver() }
            onHold?()
        } : nil
        let displays = problem == nil ? Task { try await camera.find() } : nil
        press = Press(startedAt: .now, problem: problem, takeover: takeover, displays: displays)
        guard problem == nil else { return }
        connector.warm(model: model, system: system)
        cues.play(.listen)
        if !isAnswering { phase = .listening }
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

    func finishListening() {
        guard let press else { return }  // stopped while the keys were down
        mark(.released)
        guard press.startedAt.duration(to: .now) >= Timing.shortestQuestion else { return finishTap(press) }
        endPress()
        stopReply()
        if let problem = press.problem { return fail(problem) }
        onHold?()  // the timer can be a moment later than the keys
        cues.play(.heard)
        phase = .thinking
        let pointedAt = drawings.boardAtPointer
        run { [self] in
            // The pictures are taken now, not when the words are ready: by then the user may be somewhere else. They
            // are dropped if there turns out to be no question.
            async let screens = captureScreens(found: press.displays)
            let transcript = try await dictation.finish()
            try Task.checkCancellation()
            mark(.transcript)
            let question = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !question.isEmpty else {
                return fail("Wisp did not hear any words. Keep both keys down while you talk.")
            }
            if let words = answerAboutLaTeX(to: question, pointingAt: pointedAt) { return try await tell(words, answering: question) }
            try await respond(to: question, on: try await screens)
        }
    }

    private func finishTap(_ tap: Press) {
        abandonListening()
        let (next, isDouble) = taps.tapped(from: tap.startedAt, to: .now)
        taps = next
        if isDouble { onDoublePress?() }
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
                report(connector.failure(from: error))
            }
        }
    }

    private func report(_ error: Error) {
        if error as? ClaudeError == .refused {  // what was said and drawn until then is withdrawn
            draft = nil
            drawings.withdraw()
        }
        keepInterruptedReply()
        let isSetupGap = error as? ScreenCaptureError == .permissionNeeded || connection.missing != nil
        fail(Problem(error.localizedDescription, blocks: isSetupGap ? .typing : nil))
    }

    private func captureScreens(found displays: Task<[Shot], Error>? = nil) async throws -> [CapturedScreen] {
        do {
            let screens = try await camera.capture(found: displays)
            mark(.pictures)
            permissions.pictureAttempted(isAllowed: true)
            return screens
        } catch ScreenCaptureError.permissionNeeded {
            permissions.pictureAttempted(isAllowed: false)
            throw ScreenCaptureError.permissionNeeded
        }
    }

    private func respond(to question: String, on screens: [CapturedScreen]) async throws {
        try Task.checkCancellation()
        hasMemory = true
        speaker.expectAnswer(to: question)
        drawings.onPoint = { [weak self] in self?.point(at: $0, on: screens) }
        drawings.onMark = { [weak self] in self?.onPoint?($0) }
        let board = drawings.begin(question: question, on: screens, isDrawing: isDrawing)
        let pieces = try await connector.ask(ScreenQuestion(
            prompt: [board, LaTeXNote.text(for: question), question].compactMap { $0 }.joined(separator: "\n\n"), images: screens.map(\.image),
            history: conversation.exchanges, model: model, system: system
        ))
        mark(.asked)
        let reply = PointTagParser.parse(try await speak(pieces, answering: question))
        let hasDrawn = drawings.hasDrawn || drawings.hasPointed
        let silent = hasDrawn ? Drawings.wordsForSilence : reply.target?.label ?? ""
        let answer = reply.spoken.isEmpty ? silent : hasDrawn ? AnswerSplitter.joined(reply.spoken) : reply.spoken
        guard !answer.isEmpty else { throw ClaudeError.emptyReply }
        if reply.spoken.isEmpty { say(answer) }
        if let words = copyAnswer(to: question) { say(words) }
        draft = nil
        remember(Exchange(user: question, assistant: answer))
        if let target = reply.target, !drawings.hasPointed { point(at: target, on: screens) }
        try await waitForSpeechToEnd()
        phase = .idle
        drawings.voiceEnded()
        guard reply.target != nil || drawings.hasPointed else { return }
        try await pause(for: Timing.pointLinger)
        overlay?.returnHome()
    }

    /// Draws each draw line and speaks each sentence as soon as it is complete. Returns all the words, an old point tag included.
    private func speak(_ pieces: AsyncThrowingStream<String, Error>, answering question: String) async throws -> String {
        var reply = ReplyDraft(question: question)
        var isFirst = true
        for try await delta in pieces {
            try Task.checkCancellation()
            if isFirst { mark(.firstText) }
            isFirst = false
            let (next, sentences) = reply.appending(drawings.words(in: delta))
            reply = next
            draft = next
            sentences.forEach(say)
        }
        // A cancelled AsyncThrowingStream ends quietly, so a cut-off reply would look complete without this check.
        try Task.checkCancellation()
        let (whole, sentences) = reply.appending(drawings.finish())
        (sentences + whole.finish()).forEach(say)
        return whole.text
    }

    func say(_ sentence: String) {
        let isFirst = phase != .speaking
        if isFirst { phase = .speaking }
        speaker.enqueue(sentence)
        if isFirst { mark(.firstSpeech) }
    }

    private func mark(_ milestone: Milestone) {
        milestone.signpost()
        onMilestone?(milestone)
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

    private func point(at target: PointTarget, on screens: [CapturedScreen]) {
        guard let destination = screens.place(of: target, on: camera.displayFrames()) else { return }
        onPoint?(destination)
        overlay?.fly(to: destination, label: target.label)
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
        keepInterruptedReply()
        speaker.stop()
        drawings.stop()
        overlay?.returnHome()
    }

    func fail(_ message: String) {
        fail(Problem(message))
    }

    func dismissFailure() {
        if case .failed = phase { phase = .idle }
    }

    private func fail(_ problem: Problem) {
        speaker.stop()
        drawings.stop()
        overlay?.returnHome()
        shownProblem = problem
        phase = .failed(problem.message)
        Announcer.announce(problem.message)
    }
}
