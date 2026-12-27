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

    private weak var state: AppState?
    private let isBrowserInFront: () -> Bool
    private var last: (wish: InstantWish, at: ContinuousClock.Instant)?
    private lazy var stage = InstantStage(state)
    private lazy var steps = state.map { OwnSteps(tools: $0.hands.plainTools, stage: stage) }
    var now: () -> ContinuousClock.Instant = { .now }

    init(isBrowserInFront: @escaping () -> Bool) { self.isBrowserInFront = isBrowserInFront }

    func connect(to state: AppState) { self.state = state }

    // MARK: - The words

    /// Nil if it is none, or none that means anything here and now. Changes nothing.
    func command(in sentence: String) -> Command? {
        guard let wish = InstantWords.wish(in: sentence) else { return nil }
        switch wish {
        case let .again(how): return repeating(how)
        case let .browserKey(chord): return isBrowserInFront() ? Command(wish: .key(chord), again: .key(chord)) : nil
        case .scroll, .key, .click, .stop: return Command(wish: wish, again: wish)
        }
    }

    /// Whether these words need no more, so that nobody has to wait for them.
    func isComplete(_ words: String) -> Bool { InstantWords.isComplete(words) && command(in: words) != nil }

    func remember(_ command: Command) { last = (command.again, now()) }
    func forget() { last = nil }

    private func repeating(_ how: InstantRepeat) -> Command? {
        let recent = last.flatMap { $0.at.duration(to: now()) <= Self.repeatTime ? $0.wish : nil }
        let page = how == .page ? InstantWish.scroll(.down, .pages(1)) : nil
        guard let wish = recent?.repeated(how) ?? page else { return nil }
        return Command(wish: wish, again: how == .aLittle ? recent ?? wish : wish)
    }

    // MARK: - Doing it

    /// Returns once it is done, and nil if there is nothing to tell. Throws when Wisp must not act at all.
    /// - Parameter pointer: In AppKit global coordinates. Nil when the command was typed.
    func carryOut(_ wish: InstantWish, at pointer: CGPoint?) async throws -> News? {
        guard let state, let steps else { return nil }
        let place = pointer.map { QuartzSpace.flipped($0, mainHeight: TaskCamera.mainHeight) }
        let isOnBoard = pointer.map { pointer in state.drawings.boards.contains { $0.frame.contains(pointer) } } ?? false
        if isOnBoard, case let .click(kind, _) = wish, let place { return try await clickBoard(kind, at: place) }

        let screens = state.camera.displayFrames().enumerated().map(Self.screen)
        // One pixel is one point, so the place of the pointer is a pixel.
        let target = place.flatMap { place in screens.lazy.compactMap { $0.pixel(of: place) }.first }.map(HandTarget.pixel)
        if case .click = wish, target == nil { return .says(HandsFailure.offScreen.inFewWords(isScrolling: false)) }
        stage.begin(wish)
        defer { stage.end() }
        var scroll: ScrollCheck?
        do {
            let end = try await steps.run(on: screens, asksBeforeRisky: state.asksBeforeRisky, after: { await state.hands.isOver() }) { [self] app in
                if case let .scroll(direction, _) = wish { scroll = await check(direction, from: place, in: app) }
                return step(for: wish, at: target, scroll).map { [$0] } ?? []
            }
            stage.end()  // before the wait below
            guard end == .done("") else { return news(of: end) }
            return try await scroll?.news { [self] in await sight(at: $0, $1) }
        } catch let failure as HandsFailure {
            return .says(failure.inFewWords(isScrolling: scroll != nil))
        }
    }

    private func step(for wish: InstantWish, at target: HandTarget?, _ scroll: ScrollCheck?) -> HandStep? {
        switch wish {
        case let .key(chord, times): return HandStep(.key(chord, times: times))
        case let .click(kind, _): return target.map { HandStep(.click($0, kind), isSafe: true) }
        case let .scroll(direction, amount):
            return HandStep(.scroll(direction, steps: amount.steps(inHeight: scroll?.height), at: scroll?.isAtPointer == true ? target : nil))
        // `command(in:)` has made something else of these.
        case .browserKey, .again, .stop: return nil
        }
    }

    private static func screen(_ index: Int, _ frame: CGRect) -> ScreenFrame {
        ScreenFrame(
            number: index + 1, pixelWidth: Int(frame.width), pixelHeight: Int(frame.height),
            frame: QuartzSpace.flipped(frame, mainHeight: TaskCamera.mainHeight)
        )
    }

    /// A board of Wisp's own takes the click like any window, and nothing behind it is asked about.
    private func clickBoard(_ kind: ClickKind, at place: CGPoint) async throws -> News? {
        guard let state, state.permissions.accessibility else { throw AccessError.notAllowed }
        let events = InputPlanner.steps(for: .click(.pixel(PicturePixel(x: 0, y: 0)), kind), aim: Aim(point: place))
        try await InputRunner(gate: InputGate(poster: state.hands.plainTools.poster)).run(events)
        return nil
    }

    private func news(of end: HandsOutcome) -> News? {
        switch end {
        case .stopped(.declined): .shows("Okay, I left it.")
        case .stopped(.unanswered): state.map { .shows($0.hands.log.words(forNoAnswerTo: stage.question)) }
        case .stopped(.escape), .stopped(.talkShortcut): .shows("Stopped.")
        // Such as their own hand on the mouse, which they know of.
        default: nil
        }
    }

    // MARK: - Where to scroll

    /// What the pointer is on, if that scrolls or belongs to the window in front, and otherwise the middle of that window.
    private func check(_ direction: ScrollDirection, from pointer: CGPoint?, in app: WispHandsCore.FrontApp?) async -> ScrollCheck {
        let window = app?.frame
        if let pointer {
            let sight = await sight(at: pointer, direction)
            if window?.contains(pointer) ?? true || sight?.canScroll == true {
                return ScrollCheck(direction: direction, place: pointer, isAtPointer: true, window: window, before: sight)
            }
        }
        let middle = window.map { CGPoint(x: $0.midX, y: $0.midY) }
        var before: ScrollSight?
        if let middle { before = await sight(at: middle, direction) }
        return ScrollCheck(direction: direction, place: middle, isAtPointer: false, window: window, before: before)
    }

    private func sight(at place: CGPoint, _ direction: ScrollDirection) async -> ScrollSight? {
        await (state?.hands.plainTools.listing as? any ScrollReading)?.scrollSight(at: place, going: direction, within: ScrollCheck.sightTime)
    }
}

/// Whether a scroll has moved anything. Only the scroll bars can say so for certain, and not every app has some.
private struct ScrollCheck {
    /// How long looking for them may hold up the scroll.
    static let sightTime: Duration = .milliseconds(15)
    /// When it has to be seen in them.
    static let scrollTime: Duration = .milliseconds(300)

    let direction: ScrollDirection
    let place: CGPoint?
    let isAtPointer: Bool
    let window: CGRect?
    let before: ScrollSight?

    /// Of what is scrolled, or of the window.
    var height: Double? { before?.height ?? window.map { Double($0.height) } }

    func news(looking: (CGPoint, ScrollDirection) async -> ScrollSight?) async throws -> InstantHands.News? {
        guard let place, let before, before.canTell else { return nil }
        try await Task.sleep(for: Self.scrollTime)
        try Task.checkCancellation()
        switch await looking(place, direction)?.stuck(going: direction, since: before) {
        case .atEnd: return .shows(end)
        case .notMoving: return .shows("That didn't scroll.")
        case nil: return nil
        }
    }

    private var end: String {
        switch direction {
        case .up: "That's the top."
        case .down: "That's the end."
        case .left, .right: "That's as far as it goes."
        }
    }
}

/// What `OwnSteps` asks of the app. It holds on to this, so this must not hold on to the app.
@MainActor
private final class InstantStage: HandsStage {
    /// How long the window server may take to know that a board lets things through.
    private static let boardTime: Duration = .milliseconds(20)

    private weak var state: AppState?
    private var isClick = false, isScroll = false
    /// What the person was asked last.
    private(set) var question: RiskQuestion?

    init(_ state: AppState?) { self.state = state }

    func begin(_ wish: InstantWish) {
        (isClick, isScroll) = (false, false)
        if case .click = wish { isClick = true }
        if case .scroll = wish { isScroll = true }
    }

    func end() { if state?.isActing == false { state?.drawings.isActing = false } }

    /// The panel would get the keys. Boards let the wheel through, and leave Escape to the app in front. A click is meant for what is seen there.
    func willAct() async {
        guard let state else { return }
        state.onAct?()
        guard !isClick else { return }
        state.drawings.isActing = true
        // Being cancelled is no error here: whoever did it has stopped the step.
        if isScroll, !state.drawings.boards.isEmpty { try? await Task.sleep(for: Self.boardTime) }
    }

    func confirm(_ question: RiskQuestion) async -> Bool {
        guard let state else { return false }
        self.question = question
        state.cues.play(.ask)
        Announcer.announce(question.text)
        let isYes = await state.confirmRisk(question)
        // The panel may be open again.
        if isYes { state.onAct?() }
        return isYes
    }

    func approach(_ aim: Aim, for command: HandCommand) {}
    func hear(_ text: String) {}
    func replyEnded() {}
}

private extension HandsFailure {
    /// For somebody who has just asked for it and looks at the screen.
    func inFewWords(isScrolling: Bool) -> String {
        switch self {
        case .passwordField: "Passwords are yours to type."
        case .noFocus, .focusLeft: "Nothing there takes keys."
        case .gone: "Another window came up."
        case .covered: "Something is in front of it."
        case .dimmed: "That one is dimmed."
        case .offScreen, .noPicture: "That's off the screen."
        case .notAnswering: "That app isn't answering."
        case .system where isScrolling: "There's no window to scroll."
        default: "That didn't work."
        }
    }
}

extension FrontApp {
    static func isBrowser() -> Bool { name().map(BrowserNames.contains) ?? false }
}
