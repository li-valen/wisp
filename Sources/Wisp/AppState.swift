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
        // The answer to a new question stands where the settings are. As long as an answer waits, nobody knows whether there is one. One for a guest
        // stands nowhere.
        didSet {
            if phase == .thinking, oldValue != .speaking, paused == nil, door.guest == nil, isShowingMore { isShowingMore = false }
            if !isAnswering, paused == nil { drawings.mark(nil) }  // whatever was said about a part of a board is over
        }
    }
    @Published var lastReply = ""
    @Published var lastQuestion = ""
    /// Whether Claude was asked anything since the last `clearHistory()`. A question that was stopped before its first word
    /// leaves no answer, but Claude Code still remembers it with its pictures.
    @Published var hasMemory = false
    /// Whether the question before a risky step waits for their yes.
    @Published var isAsking = false
    /// Whether the answer under way has begun to use the Mac.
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
    /// Whether `notice` says that a task waits for the person.
    var isWaitNoticeShown = false
    /// What the notice at the end of a task says on top of how it ended, and that notice.
    var whereItIs: String?, endNote: EndNote?
    /// How a task ended, once it can hang beside the companion.
    let endNotes = PassthroughSubject<CompanionNote, Never>()
    /// Whether Wisp listens by itself, see AppState+HandsFree.swift.
    @Published var isHandsFree = false
    let handsFree = HandsFree()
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
    /// The person's own. An answer goes by `proofs`, `tutor` and `record`, which are somebody else's while a guest is answered: DoorVisitor.swift.
    let ownProofs: ProofDesk, ownTutor: Tutor
    /// Shows them one step after the other.
    let guide = GuideDesk()
    let shelf: BoardShelf
    let diary: Diary
    let memory: Memory
    let solvers: Solvers
    let clipboard: Clipboard
    let loginItem: LoginItem
    let updates: Updates
    /// Lets Claude Code use Wisp.
    let door: Door
    /// Looks and asks while the person is still talking, see AppState+HeadStart.swift.
    let headStart: HeadStart<EarlyWork>
    let early: EarlyWork
    let ownRecord = AnswerRecord()  // what the last answer cost, how long it took and what went wrong
    /// What clicks, types and opens things.
    let hands: Hands
    /// Says under the menu bar what a task does.
    let taskSlip: TaskSlip
    /// Does short commands without Claude, see AppState+Instant.swift.
    let instant: InstantHands
    /// Asks the person before a risky step.
    let confirmRisk: Senses.ConfirmRisk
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
    /// Called before a short command. The panel goes then whatever is in it, because the keys are for the app in front.
    var onCommand: (() -> Void)?
    /// Called before Wisp first clicks or types for an answer. The panel goes then, unless somebody is typing in it.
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
            speaker.captions.look()
            shelf.endUndo()
            diary.endUndoForgetting()
            if phase == .idle { notice = nil }
        }
    }

    private static let modelDefaultsKey = "model"

    var camera: Camera
    /// See `frontPlace`.
    let frontWindow: Senses.FrontWindowLook
    let defaults: UserDefaults
    /// The keys to hold, and listening for them.
    let shortcuts: ShortcutStore
    var overlay: (any Companion)?
    private var drawingWindows: DrawingWindows?
    var ownConversation = Conversation()
    /// The answer that is arriving now, and what has to stay the same until it is over.
    var draft: ReplyDraft?
    var answering: Answering?
    let cues: any CuePlaying
    var press: Press? { didSet { talkChanged() } }
    var isShutDown = false
    var shownProblem: Problem?
    var replyTask: Task<Void, Never>?
    /// See AppState+Paused.swift.
    var paused: PausedAnswer? { didSet { talkChanged() } }
    var copyWhenDone: Sentence?, hasMovedPage = false
    /// See AppState+BesideTask.swift.
    var taskEnd = TaskEnd.other
    var isBesideTask = false, newsStays: ContinuousClock.Instant?, stopping: Task<Void, Never>?
    /// See AppState+Undo.swift, and `showNews`.
    var ownDeed: OwnDeed?, stopNews: String?
    /// What became of the task that the question for Claude has put an end to, until the answer shows something.
    var endedTask: (words: String, isShown: Bool)?
    /// Where it was done. Nil if nobody knows, or if it was in no app.
    var deedPlace: FrontPlace?
    /// The short command that is being carried out, see `runCommand`, and what became of the task that was stopped last.
    var commandAtWork: UUID?, stoppedLog: TaskLog?
    /// See AppState+Recalled.swift.
    var recalled: RecalledTalk?
    var setupTask: Task<Void, Never>?
    /// Asks Claude how something moves, see AppState+Motion.swift.
    var stepsTask: Task<Void, Never>?
    /// Whose steps those are.
    var stepsBoard: UUID?
    /// Notes when the first thing of an answer can be seen, see FirstInk.swift.
    var inkTask: Task<Void, Never>?
    /// Says what goes on if the answer lets wait for itself.
    let longWait = LongWait()
    private var setupChanges: AnyCancellable?

    init(connector: Connector, senses: Senses? = nil, defaults: UserDefaults = .standard) {
        let senses = senses ?? Senses()
        (permissions, dictation, speaker) = (senses.permissions, senses.dictation, senses.speaker)
        (camera, cues, drawings) = (senses.camera, senses.cues, senses.drawings)
        taskSlip = TaskSlip(on: senses.drawings.workSlips)
        (diary, memory) = (senses.diary, senses.memory)
        (ownProofs, ownTutor) = (senses.proofs, senses.tutor)
        (shelf, clipboard, loginItem, door) = (senses.shelf, senses.clipboard, senses.loginItem, senses.door)
        (solvers, updates) = (senses.solvers, senses.updates)
        (hands, confirmRisk) = (Hands(senses.hands, camera: senses.camera, pages: senses.pages), senses.confirmRisk)
        instant = InstantHands(isBrowser: senses.isBrowser, knob: senses.knob)
        frontWindow = senses.frontWindow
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
        dictation.onSettled = { [weak self] in self?.settled(on: $0) }
        speaker.onFirstSound = { [weak self] in self?.mark(.firstSound) }
        hands.connect(to: self)
        instant.connect(to: self)
        door.connect(to: self)
        early.state = self
        connectEars()
        connectShelf()
        connectDiary()
        connectHandover()
        connectTaskSlip()
        connectMotion()
        connectVoice(senses.hearing)
        connectMarks()
        guide.connect(to: self, hearing: senses.clicks)
        connectLongWait()
        // They have asked for it, so a task that goes on does not paste it for something of its own.
        clipboard.noting { [weak self] in if self?.isActing == true { self?.hands.didForThem(.copy) } }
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
        handsFree.window = ListeningWindow(handsFree.board, in: drawings)
        hands.watchOwnClicks()
        trail.window = TrailWindow(trail)
        loadKey()
        refreshSetup()
        updates.begin(in: defaults)
        Task {  // once the menu bar icon is there
            getReady()
            await early.getReady()
        }
    }

    /// Stops everything, including what runs outside Wisp. Call it before quitting: nothing can be asked from then on.
    func shutdown() async {
        isShutDown = true
        gate.close()
        door.close()
        endHandsFree()
        cancel()
        tutor.close()
        guide.end()
        speaker.shutdown()
        ears.model?.turnOff()
        await shelf.settle()
        await diary.settle()
        await connector.shutdown()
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
        if (error as? ClaudeError)?.alike == .refused {  // what was said and drawn until then is withdrawn
            draft = nil
            drawings.withdraw()
            tutor.withdraw()
        }
        keepInterruptedReply()
        if error as? AccessError == .notAllowed { permissions.isWantedForSteps = true }
        let isSetupGap = error as? ScreenCaptureError == .permissionNeeded || connection.missing != nil
        // Whoever hears only that the connection was lost would send it a second time.
        let words = [error.localizedDescription, isActing ? hands.log.whatIsDone : nil].compactMap { $0 }.joined(separator: " ")
        fail(Problem(words, blocks: isSetupGap ? .typing : nil, cause: error))
    }
}
