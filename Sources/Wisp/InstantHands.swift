import CoreGraphics
import WispCore
import WispHandsCore

/// Does what a short command asks for, at once and without Claude: no picture, no flight, no words when it worked. The steps go through `OwnSteps`,
/// so a click on Send asks first, as ever.
@MainActor
final class InstantHands {
    struct Command: Equatable {
        let wish: InstantWish
        /// What "again" means afterwards. Each "a little more" is half of the first one, and not of the one before.
        let again: InstantWish
    }

    /// What there is to tell about it.
    enum News: Equatable {
        case says(String)
        /// Without the voice: they are looking at it.
        case shows(String)
    }

    /// How long "again" means the last command.
    static let repeatTime: Duration = .seconds(15)
    /// How long "the answer" is the one that Wisp has given. Later it can be one on the screen as well.
    static let answerTime: Duration = .seconds(180)

    private(set) weak var state: AppState?
    let isBrowser: (pid_t?) -> Bool
    /// How many commands are being carried out, or asked about.
    private var atWork = 0
    var isAtWork: Bool { atWork > 0 }
    /// What is being opened, as people call it.
    private(set) var opening: String?
    /// The volume of the Mac, and what it was before it was turned to 0.
    var knob: SoundKnob, loudness: Double?
    private var last: (wish: InstantWish, at: ContinuousClock.Instant)?
    /// When the last answer was there, and how often the clipboard had changed by then.
    var answered: (at: ContinuousClock.Instant, change: Int)?
    private lazy var stage = InstantStage(state)
    private lazy var alone = state.map { OwnSteps(tools: $0.hands.plainTools, stage: stage) }
    private lazy var beside = state.map { OwnSteps(tools: $0.hands.besideTools, stage: stage) }
    /// While something waits, its hands know which window it is about. So these are others.
    var tools: HandsTools? { state.map { $0.paused == nil ? $0.hands.plainTools : $0.hands.besideTools } }
    var now: () -> ContinuousClock.Instant = { .now }

    init(isBrowser: @escaping (pid_t?) -> Bool, knob: SoundKnob = .none) { (self.isBrowser, self.knob) = (isBrowser, knob) }

    func connect(to state: AppState) { self.state = state }

    // MARK: - The words

    /// Nil if it is none, or none that means anything here and now. Changes nothing.
    /// - Parameter askedIn: The app in which it was said. Nil for the one in front, as long as it is still being said.
    func command(in sentence: String, isSpoken: Bool = true, askedIn: pid_t? = nil) -> Command? {
        guard let wish = InstantWords.wish(in: sentence, isSpoken: isSpoken, among: names, language: language) else { return nil }
        guard case let .again(how) = wish else { return command(for: wish, again: wish, in: askedIn) }
        // What the person has had done is nothing that a guest can repeat.
        let recent = state?.door.guest == nil ? last.flatMap { $0.at.duration(to: now()) <= Self.repeatTime ? $0.wish : nil } : nil
        guard let next = recent?.repeated(how) ?? how.alone else { return nil }
        return command(for: next, again: how == .aLittle ? recent ?? next : next, in: askedIn)
    }

    /// What is remembered stays the wish for a browser: by the time of "again", the same keys may do something else in another app.
    private func command(for wish: InstantWish, again: InstantWish, in app: pid_t?) -> Command? {
        guard case let .browserKey(chord) = wish else { return Command(wish: wish, again: again) }
        return isBrowser(app) ? Command(wish: .key(chord), again: again) : nil
    }

    /// Whether these words need no more, so that nobody has to wait for them.
    func isComplete(_ words: String, askedIn: pid_t? = nil) -> Bool {
        (InstantWords.isComplete(words) || needsNoMore(words)) && !VoiceWords.isBegun(words) && command(in: words, askedIn: askedIn) != nil
    }

    /// What "again" would not repeat is not kept, such as a text.
    func remember(_ command: Command) { last = command.again.repeated(.same) == nil ? nil : (command.again, now()) }
    func forget() { last = nil }
    /// Whether "again" means a command that was done.
    var canRepeat: Bool { last.map { $0.at.duration(to: now()) <= Self.repeatTime } ?? false }

    // MARK: - Doing it

    /// Returns once it is done, and nil if there is nothing to tell. Throws when Wisp must not act at all.
    /// - Parameters:
    ///   - pointer: Where it was when the keys were let go, in AppKit global coordinates. Nil when the command was typed.
    ///   - askedIn: What was in front then, see `Sentence`.
    ///   - onChange: Called right before something changes on the screen, and never if they say no to that.
    func carryOut(
        _ wish: InstantWish, at pointer: CGPoint?, askedAt: ContinuousClock.Instant = .now, askedIn: FrontPlace? = nil,
        onChange: @escaping @MainActor @Sendable () -> Void = {}
    ) async throws -> News? {
        guard let state, let tools, let steps = state.paused == nil ? alone : beside else { return nil }
        atWork += 1
        defer { atWork -= 1 }
        if case let .volume(change) = wish { return await turn(change) }
        if case .shot = wish { return nil }  // `AppState` takes it, which knows what was circled
        if !wish.isScroll, let askedIn, hasChangedTab(askedIn, since: askedAt) { return .shows(Self.otherTab) }
        let map = PointerMap(displays: state.camera.displayFrames())
        if case let .click(kind, _) = wish, let pointer {
            if state.drawings.boards.contains(where: { $0.frame.contains(pointer) }) { return try await clickBoard(kind, at: map.place(of: pointer)) }
            if map.target(at: map.place(of: pointer)) == nil { return .says(HandsFailure.offScreen.inFewWords(for: wish)) }
        }
        stage.begin(wish)
        opening = if case let .open(wish) = wish { wish.name } else { nil }
        if opening != nil, state.paused != nil { state.hands.letsStay() }  // a task may have it behind their window
        defer {
            stage.end()
            opening = nil
        }
        var scroll: InstantScroll?
        do {
            let end = try await steps.run(
                on: map.screens, asksBeforeRisky: state.asksBeforeRisky, isTheirWish: state.door.guest == nil, askedAt: askedAt,
                askedIn: wish.isScroll ? nil : askedIn?.ofTheHands, after: { await Self.earlierSteps(of: state) }, onAct: onChange
            ) { [self] app in
                guard case let .scroll(direction, amount) = wish else { return known(wish, at: pointer.map(map.place).flatMap(map.target)) }
                // Not where the keys were let go: that would pull back a pointer that has moved on.
                let now = map.place(of: state.camera.pointer())
                let found = await InstantScroll.find(direction, from: now, isTyped: pointer == nil, in: app, on: map, by: tools.listing)
                scroll = found
                return [found.step(amount)]
            }
            state.drawings.isStoppedByEscape = end == .stopped(.escape)
            stage.end()  // before the wait below
            if let place = scroll?.wayBack(from: map.place(of: state.camera.pointer())) { try await post([.post(.move(to: place))]) }
            guard end == .done("") else { return news(of: end) }
            if case let .open(wish) = wish { return await news(of: wish, after: steps.opened, in: stage.sight) }
            return try await scroll?.news()
        } catch let failure as HandsFailure {
            // They write on beside what was to scroll, and a voice in the middle of that disturbs more than it helps.
            return wish.isScroll ? .shows(failure.inFewWords(for: wish)) : .says(failure.inFewWords(for: wish))
        }
    }

    /// A task may just be ending, and uses the same mouse until then. One that waits for this finishes its step.
    private static func earlierSteps(of state: AppState) async {
        if state.paused == nil { await state.hands.isOver() } else { await state.hands.isAtRest() }
        await state.door.hands.isOver()
        await state.door.hasLooked()
    }

    /// Whoever points at something or names a key knows what it does. So nothing without a name has to be explained first, and what is known to be risky
    /// asks as ever.
    private func known(_ wish: InstantWish, at target: HandTarget?) -> [HandStep] {
        switch wish {
        case let .key(chord, times): [HandStep(.key(chord, times: times), isSafe: true)]
        case let .click(kind, _): target.map { [HandStep(.click($0, kind), isSafe: true)] } ?? []
        case let .open(wish): [HandStep(.open(wish.address), isSafe: true)]
        case let .type(text): [HandStep(.type(text: text), isSafe: true)]
        // `carryOut`, `command(in:)` and `AppState` have made something else of these.
        case .scroll, .browserKey, .again, .stop, .volume, .answer, .shot: []
        }
    }

    /// A board of Wisp's own takes the click like any window, and nothing behind it is asked about.
    private func clickBoard(_ kind: ClickKind, at place: CGPoint) async throws -> News? {
        guard let state, state.permissions.accessibility else { throw AccessError.notAllowed }
        try await post(InputPlanner.steps(for: .click(.pixel(PicturePixel(x: 0, y: 0)), kind), aim: Aim(point: place)))
        return nil
    }

    private func post(_ events: [InputStep]) async throws {
        guard let tools else { return }
        try await InputRunner(gate: InputGate(poster: tools.poster)).run(events)
    }

    private func news(of end: HandsOutcome) -> News? {
        if let words = state?.door.lastWords(for: end) { return .says(words) }
        return switch end {
        case .stopped(.declined): .shows("Okay, I left it.")
        case .stopped(.unanswered): state.map { .shows($0.hands.log.words(forNoAnswerTo: stage.question)) }
        case .stopped(.escape): .shows(AppState.wordsForStopped)
        case .gaveUp(.busy): .shows(Self.inUse)
        default: nil
        }
    }
}

/// What `OwnSteps` asks of the app. It holds on to this, so this must not hold on to the app.
@MainActor
private final class InstantStage: HandsStage {
    private weak var state: AppState?
    /// Escape is for the app in front then, and the list of questions and the shelf go, because they have the keyboard. A click is meant for what is seen
    /// there, and nothing is in the way of an app that opens, which can take some seconds.
    private var needsKeyboard = false
    /// What the person was asked last.
    private(set) var question: RiskQuestion?
    /// Where something is that was opened, if that is not in front of them.
    private(set) var sight: Sight?

    init(_ state: AppState?) { self.state = state }

    func begin(_ wish: InstantWish) {
        sight = nil
        needsKeyboard = switch wish {
        case .click, .open, .shot: false
        case .scroll, .key, .browserKey, .again, .stop, .type, .volume, .answer: true
        }
    }

    func end() {
        guard let state, !state.isActing else { return }
        (state.drawings.isActing, state.drawings.isLending) = (false, false)
    }

    /// The panel would get the keys.
    func willAct() async {
        guard let state else { return }
        state.onAct?()
        // What the person is typing there is not for a guest to close.
        if state.door.guest == nil { state.onCommand?() }
        if needsKeyboard { state.drawings.isActing = true }
    }

    func confirm(_ question: RiskQuestion) async -> Bool { await confirm(question) {} }

    func confirm(_ question: RiskQuestion, show: @escaping @MainActor () async -> Void) async -> Bool {
        guard let state else { return false }
        let question = state.door.signed(question)
        self.question = question
        guard state.hands.log.openQuestion == nil else { return false }  // it would take the place of the one that a task waits for
        state.cues.play(.ask)
        Announcer.announce(question.text)
        return await state.confirmRisk(question, show)
    }

    func lends(_ isLending: Bool, for aim: Aim) async { await state?.lends(isLending, for: aim) }

    func approach(_ aim: Aim, for command: HandCommand) {}
    func isOutOfSight(_ app: String, _ sight: Sight) { self.sight = sight }
    func wentBack(_ app: Int32) { state?.wentBack(app) }
    func hear(_ text: String) {}
    func replyEnded() {}
}

extension FrontApp {
    /// - Parameter app: Nil for the one in front.
    static func isBrowser(_ app: pid_t?) -> Bool { name(of: app).map(BrowserNames.contains) ?? false }
}
