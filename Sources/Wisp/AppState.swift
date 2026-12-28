import AppKit
import Combine
import HeadStartCore
import WispCore
import WispHandsCore

/// Owns the conversation: hears the question, asks Claude about the screen, speaks the answer and points.
///
/// Everything runs on the main actor, and `replyTask` holds the one piece of work in flight. New work cancels it
/// first, so a cancelled task only has to check for cancellation after each `await` before it changes any state. That
/// includes sleeping, which can end normally although the cancellation came first.
@MainActor
final class AppState: ObservableObject {
    // These three are set only here and in extensions of this class.
    @Published var phase: Phase = .idle {
        // The answer to a new question stands where the settings are.
        didSet { if phase == .thinking, oldValue != .speaking, isShowingMore { isShowingMore = false } }
    }
    @Published var lastReply = ""
    @Published var lastQuestion = ""
    /// Whether Claude was asked anything since the last `clearHistory()`. A question that was stopped before its first word
    /// leaves no answer, but Claude Code still remembers it with its pictures.
    @Published var hasMemory = false
    /// Whether the answer under way has begun to use the Mac. Then Wisp's own windows stand back.
    @Published var isActing = false {
        didSet { if isActing != oldValue { actingChanged() } }
    }
    @Published var model: ClaudeModel {
        didSet { defaults.set(model.rawValue, forKey: Self.modelDefaultsKey) }
    }
    /// How Wisp reaches Claude, and whether that works.
    @Published private(set) var connection: ConnectionState
    /// Whether the shortcut is being watched, and if not, why.
    @Published private(set) var shortcut: HotkeyGate.Status = .notAllowed
    /// The keys to hold, for the middle of a sentence: "Control and Option".
    @Published private(set) var shortcutName = ""
    /// What Wisp said by itself last, such as what came of a copy, and how a task ended. It is shown as well, for whoever has the sound off,
    /// until something else happens. What Wisp says by itself is neither in `lastReply` nor in the conversation.
    @Published var notice: String?
    /// Whether the panel shows the settings that are rarely changed.
    @Published var isShowingMore = false {
        didSet { if oldValue, !isShowingMore { dropSmallQuestions() } }
    }
    /// What else is open in the panel until it closes.
    @Published var rows = PanelRows()
    /// Whether the companion is gone for now, see AppState+Presence.swift.
    @Published var isHidden = false {
        didSet { companionWentOrCame() }
    }

    let permissions: Permissions
    let dictation: Dictation
    let speaker: Speaker
    /// Which microphone Wisp listens with, and for which language.
    let ears: EarSettings
    let connector: Connector
    let drawings: Drawings
    let proofs: ProofDesk
    let tutor: Tutor
    let shelf: BoardShelf
    let diary: Diary
    let memory: Memory
    let clipboard: Clipboard
    let loginItem: LoginItem
    /// Looks and asks while the person is still talking, see AppState+HeadStart.swift.
    let headStart: HeadStart<EarlyWork>
    let early: EarlyWork
    let record = AnswerRecord()  // what the last answer cost, how long it took and what went wrong
    /// What clicks, types and opens things.
    let hands: Hands
    /// Does short commands without Claude, see AppState+Instant.swift.
    let instant: InstantHands
    /// Asks the person before a risky step.
    let confirmRisk: @MainActor (RiskQuestion) async -> Bool
    /// The question field of the panel.
    let typed = TypedQuestion()
    /// What is circled while the keys are held.
    private(set) lazy var trail = makeTrail(following: camera.pointer)

    /// Called with a place on the desktop that is about to be pointed at or marked.
    var onPoint: ((CGPoint) -> Void)?
    /// Called when the shortcut was tapped twice.
    var onDoublePress: (() -> Void)?
    /// Called when the shortcut has been down for long enough to be a question.
    var onHold: (() -> Void)?
    /// Called before Wisp first clicks or types for an answer. Whatever of Wisp's has the keyboard has to be gone then.
    var onAct: (() -> Void)?
    /// Called at each step of a question, for the speed bench.
    var onMilestone: ((Milestone) -> Void)?
    /// Setup is only watched while the panel shows it.
    var isPanelOpen = false {
        didSet {
            shortcuts.panelChanged(isOpen: isPanelOpen)
            if isPanelOpen != oldValue { (isShowingMore, rows) = (isPanelOpen && shortcuts.needsUser, PanelRows()) }
            refreshSetup()
            guard !isPanelOpen else { return }
            dropTalk()  // or nobody could see that the microphone is on
            shelf.endUndo()
            diary.endUndoForgetting()
            if phase == .idle { notice = nil }
        }
    }

    private static let modelDefaultsKey = "model"

    let camera: Camera
    let defaults: UserDefaults
    /// The keys to hold, and listening for them.
    let shortcuts: ShortcutStore
    var overlay: (any Companion)?
    private var drawingWindows: DrawingWindows?
    var conversation = Conversation()
    /// The answer that is arriving now, and what has to stay the same until it is over.
    var draft: ReplyDraft?
    var answering: Answering?
    let cues: any CuePlaying
    var press: Press?
    var isShutDown = false
    var shownProblem: Problem?
    var replyTask: Task<Void, Never>?
    /// See AppState+Paused.swift.
    var paused: PausedAnswer?, copyWhenDone: Sentence?, hasMovedPage = false
    /// See AppState+Undo.swift, and `showNews`.
    var ownDeed: OwnDeed?, stopNews: String?
    /// See AppState+Recalled.swift.
    var recalled: RecalledTalk?
    var setupTask: Task<Void, Never>?
    private var setupChanges: AnyCancellable?

    init(connector: Connector, senses: Senses? = nil, defaults: UserDefaults = .standard) {
        let senses = senses ?? Senses()
        (permissions, dictation, speaker) = (senses.permissions, senses.dictation, senses.speaker)
        (camera, cues, drawings) = (senses.camera, senses.cues, senses.drawings)
        (diary, memory) = (senses.diary, senses.memory)
        (proofs, tutor) = (senses.proofs, senses.tutor)
        (shelf, clipboard, loginItem) = (senses.shelf, senses.clipboard, senses.loginItem)
        (hands, confirmRisk) = (Hands(senses.hands, camera: senses.camera, pages: senses.pages), senses.confirmRisk)
        instant = InstantHands(isBrowserInFront: senses.isBrowserInFront)
        self.connector = connector
        self.defaults = defaults
        ears = EarSettings(defaults: defaults, parts: senses.earParts, dictation: senses.dictation)
        early = EarlyWork(mac: senses.early, camera: senses.camera, connector: connector)
        headStart = HeadStart(work: early, defaults: defaults)
        connection = connector.state
        model = ClaudeModel(saved: defaults.string(forKey: Self.modelDefaultsKey))
        shortcuts = ShortcutStore(defaults: defaults, keyboard: senses.keyboard)
        connector.$state.assign(to: &$connection)
        shortcuts.gate.$status.assign(to: &$shortcut)
        shortcuts.$shortcut.map(\.name).assign(to: &$shortcutName)
        dictation.onText = { [weak self] in self?.hear($0, isReleased: $1) }
        speaker.onFirstSound = { [weak self] in self?.mark(.firstSound) }
        hands.connect(to: self)
        instant.connect(to: self)
        early.state = self
        connectEars()
        connectShelf()
        connectDiary()
        connectHandover()
        connectVoice(senses.hearing)
    }

    // MARK: - Lifecycle

    func start() {
        guard overlay == nil else { return }
        connectShortcut()
        // The shortcut starts working together with its permission. The rest needs the new value, which is stored later.
        setupChanges = permissions.objectWillChange.merge(with: connector.objectWillChange).sink { [weak self] in
            self?.gate.refresh()
            DispatchQueue.main.async { self?.checkSetup() }
        }

        let overlay = Overlay(state: self)
        self.overlay = overlay
        overlay.show()
        drawingWindows = DrawingWindows(drawings)
        trail.window = TrailWindow(trail)
        loadKey()
        refreshSetup()
        Task {  // once the menu bar icon is there
            getReady()
            await early.getReady()
        }
    }

    /// Stops everything, including what runs outside Wisp. Call it before quitting: nothing can be asked from then on.
    func shutdown() async {
        isShutDown = true
        gate.close()
        cancel()
        tutor.close()
        speaker.shutdown()
        await shelf.settle()
        await diary.settle()
        await connector.shutdown()
    }

    // MARK: - Asking

    /// Asks a typed question about what is on screen.
    func ask(_ text: String) {
        let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, !isShutDown else { return }
        if doBesideAnswer(typed: Sentence(text: question)) { return }
        let (hadTask, hadAnswer) = (isActing, isAnswering)
        stopEverything(keepsMarks: true)
        record.begin(isSpoken: false)
        // The pointer is where the list was, and not on what lay under it.
        let pointedAt = typed.isFromList ? nil : drawings.boardAtPointer
        switch ownAnswer(to: Sentence(text: question, board: pointedAt, hasStoppedTask: hadTask, hasStoppedAnswer: hadAnswer)) {
        case .done: return
        case let .says(words): return run { [self] in try await tell(words, answering: question) }
        case nil: tutor.cut()
        }
        refreshSetup()
        if let problem = setupProblem(for: .typing) { return fail(problem) }
        phase = .thinking
        run { [self, page = hands.pageAhead(seenIn: hands.lookAhead())] in
            try await respond(to: question, on: try await captureScreens(), pointingAt: pointedAt, page: page)
        }
    }

    /// Stops listening, thinking, speaking and pointing.
    func cancel() {
        stopEverything()
        typed.answered()
        phase = .idle
    }

    /// Opens the microphone at once, so that no word is lost. What Wisp says or shows only pauses or stays, because until the keys have
    /// been down for a moment this may be a shortcut for another app, or the first of two taps. That includes a question that was asked
    /// just now and is still being turned into text, and the reason why one failed. Marks stay until the words are known.
    /// After that the answer still waits for the first words, see AppState+Paused.swift. Only what Wisp does on the Mac ends at once, whatever the
    /// keys turn out to be for. A click is always meant, so then nothing waits for a longer hold.
    func beginListening(by way: Press.Way = .keys) {
        guard !isShutDown, !isTalking else { return }
        let wasActing = isActing
        if wasActing { cancel() }
        let isAnswering = self.isAnswering
        if isAnswering || speaker.isSpeaking { speaker.pause() }  // a failure can be read out, too, see `sayIfHidden`
        refreshSetup()
        let problem = setupProblem(for: .speaking) ?? openMicrophone()
        let takeover = problem == nil ? Task {
            do { try await pause(for: Timing.shortestQuestion) } catch { return }  // let go, or interrupted
            if way == .keys {
                takeOver()
                onHold?()
            }
            readyHeadStart()
        } : nil
        let displays = problem == nil ? Task { try await camera.find() } : nil
        press = Press(
            way: way, startedAt: .now, problem: problem, takeover: takeover, displays: displays, before: isAnswering ? .idle : phase,
            hasStoppedTask: wasActing, hasStoppedAnswer: isAnswering
        )
        if problem != nil, way == .click { finishListening() }  // which says it
        guard problem == nil else { return }
        trail.begin()
        connector.warm(model: model, system: system)
        hands.getReady()
        cues.play(.listen)
        if way == .click { takeOver() } else if !isAnswering { phase = .listening }
        beginHeadStart(found: displays)
    }

    /// The keys are down, so an answer that begins to use the Mac now is not wanted any more.
    var isHeld: Bool { press != nil }

    /// While the person still talks. The rest of the held hints only goes on arriving for somebody who may ask for it, and until it is
    /// stopped for good, Claude Code takes no other question.
    private func hear(_ soFar: String, isReleased: Bool) {
        heardWhilePaused(soFar)
        if press != nil, paused == nil, !isReleased, TutorWords.isSomethingElse(soFar) { tutor.cut() }
        headStart.heard(soFar, afterRelease: isReleased)
    }

    func finishListening() {
        guard let press else { return }  // stopped while the keys were down
        mark(.released)
        let (isHold, isClick) = (press.startedAt.duration(to: .now) >= Timing.shortestQuestion, press.way == .click)
        guard isHold || isClick else { return finishTap(press) }
        // The circle of the last question fades, and this one's stays until the answer begins.
        if paused == nil || trail.isMarking { stopReply(keepsMarks: true) }
        typed.answered()
        let marks = trail.finish()
        endPress()
        record.begin(isSpoken: true)
        if let problem = press.problem { return fail(problem) }
        if !isClick { onHold?() }  // the timer can be a moment later than the keys
        cues.play(.heard)
        phase = .thinking
        let traced = Traced(marks, on: drawings.boards)
        let pointedAt = traced.boards.last ?? drawings.boardAtPointer  // now, like the pictures
        // Looking ahead ends whatever still goes on, and an answer that waits may go on.
        let isWaiting = paused != nil, list = isWaiting ? hands.peek() : hands.lookAhead()
        let look = lookAtRelease(with: list, marked: traced, pointingAt: pointedAt, found: press.displays)
        run { [self, pointer = drawings.isPointerOnPanel ? nil : camera.pointer()] in
            defer { look.cancel() }  // the pictures are dropped if there turns out to be no question
            let transcript = try await dictation.finish(isWhole: instant.isComplete)
            try Task.checkCancellation()
            mark(.transcript)
            let question = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            let sentence = Sentence(
                text: question, board: pointedAt, parts: traced.parts(on: pointedAt), isAboutScreen: traced.isOnScreen,
                isBoardCircled: !traced.boards.isEmpty, pointer: pointer, hasStoppedTask: press.hasStoppedTask, hasStoppedAnswer: press.hasStoppedAnswer
            )
            if paused != nil, try await doBesideAnswer(sentence) { return }
            dropPaused()
            if isWaiting { hands.use(list) }
            guard !question.isEmpty else {
                return fail(Problem(press.nothingHeard(keys: shortcutName), cause: NothingHeard()))
            }
            let own = ownAnswer(to: sentence)
            if own != nil { headStart.stopAnswer() }  // the live words may have sounded like a question
            switch own {
            case .done: return
            case let .says(words): try await tell(words, answering: question)
            case nil:
                tutor.cut()  // now, and not after the pictures: winding it down takes time
                if !Secrets.isOne(question) { speaker.paper.show(heard: question) }  // others may see the screen
                try await respond(to: try await opening(for: question, about: look))
            }
        }
    }

    func endPress() {
        press?.takeover?.cancel()
        press = nil
        trail.drop()  // `finish()` came first if there is a question
    }

    // MARK: - Work in flight

    func run(_ work: @escaping @MainActor () async throws -> Void) {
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
            tutor.withdraw()
        }
        keepInterruptedReply()
        if error as? AccessError == .notAllowed { permissions.isWantedForSteps = true }
        let isSetupGap = error as? ScreenCaptureError == .permissionNeeded || connection.missing != nil
        fail(Problem(error.localizedDescription, blocks: isSetupGap ? .typing : nil, cause: error))
    }

    // MARK: - Stopping and failing

    private func stopEverything(keepsMarks: Bool = false) {
        endPress()
        dropHeadStart()
        dictation.cancel()
        stopReply(keepsMarks: keepsMarks)
    }

    func stopReply(keepsMarks: Bool = false) {
        [replyTask, paused?.work].forEach { $0?.cancel() }  // which lets go of every key and button before it returns
        (replyTask, paused) = (nil, nil)
        headStart.stopAnswer()
        windDown(keepsMarks: keepsMarks)
    }

    /// Takes away what an answer that was stopped has left.
    func windDown(keepsMarks: Bool) {
        (isActing, copyWhenDone) = (false, nil)
        if notice != nil { notice = nil }
        keepInterruptedReply()
        speaker.stop()
        drawings.stop(keepsMarks: keepsMarks)
        trail.fade()
        overlay?.returnHome()
    }

    func fail(_ message: String) {
        fail(Problem(message))
    }

    func dismissFailure() {
        if case .failed = phase { phase = .idle }
    }

    func fail(_ problem: Problem) {
        record.failed(problem.troubleName)
        headStart.stopAnswer()  // and not the hold: the keys may be down for the next question already
        paused?.work.cancel()
        paused = nil
        speaker.stop()
        isActing = false
        drawings.stop()
        overlay?.returnHome()
        shownProblem = problem
        typed.failed()
        phase = .failed(problem.message)
        Announcer.announce(problem.message)
        sayIfHidden(problem.message)
    }
}
