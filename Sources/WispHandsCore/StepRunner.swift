import CoreGraphics
import WispCore

/// Carries out the steps of one task, one after the other: aims, asks if the step is risky, shows it, acts.
@MainActor
final class StepRunner {
    /// Wisp cannot act at all, as without the permission. No other way that Claude could try would help, so the task ends.
    struct CannotStart: Error { let reason: any Error }

    /// Where the last step acted. Nil when it had no place, such as a key.
    private(set) var lastPlace: CGPoint?
    /// The app and window that the task works in: what Claude saw, or what a step of this reply has led to since. Nil when that is not
    /// known.
    var view: FrontApp?
    /// Whether something was opened that is not there yet, or something has come up that Claude has not seen.
    var needsLook = false
    private(set) var isActing = false
    let parts: HandsParts
    let now: @Sendable () -> ContinuousClock.Instant
    private let settings: HandsSettings
    private let answerTime: Duration
    private let stop: TaskStop
    private let clock: TaskClock
    /// Every screen, as in the pictures Claude is looking at.
    private var screens: [ScreenFrame] = []
    /// The numbers of those that Claude got a picture of this time.
    private var pictured: Set<Int> = []
    /// The app and window in that picture. A pixel only means something there, whatever a step has brought up since.
    private var seen: FrontApp?
    /// Whether a step has done something since Claude looked. Titles may be different because of it.
    private var hasActed = false
    /// When a step has failed because the window was called something else. Some pages change their title all the time, "Messenger" and "Anna
    /// messaged you", so that counts once in a task before the first step of a reply, and once after a yes. After that Claude has looked
    /// again, and the app decides.
    private var doubts: Set<Doubt> = []
    private enum Doubt { case firstStep, yes }
    /// How things were before the last step of this reply that may bring something up.
    var begun: Begun?
    private var memory = StepMemory()
    private var isWatching = false
    /// Whether a step is on its way right now. The mouse only gets in the way of one.
    private var isStepping = false
    /// While the question before a risky step is open and until the hand has rested after it, the mouse is theirs.
    private var isAsking = false
    /// The mouse was used while nothing was being done. Counts once there is another step.
    private var heldStop: StopReason?
    /// What the list of the first turn still has to do, if the question went out without waiting for it.
    private var opening: Opening?

    struct Opening {
        /// Done once the numbers of the last task are forgotten.
        let isReady: Task<Void, Never>
        /// Says what was in front, when Claude had to do without the list.
        let late: EarlyList?
    }

    init(
        parts: HandsParts, settings: HandsSettings, answerTime: Duration, stop: TaskStop, clock: TaskClock,
        now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }
    ) {
        self.parts = parts
        self.now = now
        self.answerTime = answerTime
        self.settings = settings
        self.stop = stop
        self.clock = clock
    }

    func checkGate() throws {
        try stop.gate.check()
    }

    /// Call it before the first step of each reply, with what Claude answers to.
    func begin(on look: ScreenLook) {
        screens = look.screens
        pictured = Set(look.pictures.map(\.screen.number))
        (view, seen) = (look.list.app, look.list.app)
        (needsLook, begun, hasActed) = (false, nil, false)
        memory.saw(look.list)
    }

    /// The question has gone out before the reader was ready for it.
    func expect(_ opening: Opening) { self.opening = opening }

    /// Returns once numbers mean what they do in this task. Call it before anything is aimed at or listed again.
    func finishOpening() async {
        guard let opening else { return }
        self.opening = nil
        await opening.isReady.value
        guard view == nil, let late = opening.late else { return }
        let list = await late.finished()
        (view, seen) = (list.app, list.app)
        memory.saw(list)
    }

    /// Returns once the step is carried out. The caller settles afterwards, so that trouble there does not count as a
    /// failed step: Claude would do it a second time.
    /// - Parameter isDoubted: Whether it may come from a page that Claude has read, so that the person has to say yes to it.
    func run(_ step: HandStep, isDoubted: Bool = false) async throws {
        isStepping = true
        defer { isStepping = false }
        if let heldStop { stop.halt(heldStop) }
        try checkGate()
        do { try await carryOut(step, isDoubted: isDoubted) } catch HandsFailure.gone {
            throw await parts.listing.sight() == .closed ? HandsFailure.windowClosed : .gone
        }
    }

    private func carryOut(_ step: HandStep, isDoubted: Bool) async throws {
        lastPlace = nil
        memory.stepBegins()
        try await startActing()
        if case let .wait(seconds) = step.command { return try await wait(seconds) }

        var cutter = StepParts()
        var left: HandStep? = step
        var isAllowed = !settings.askBeforeRisky, isDoubted = isDoubted && !isAllowed
        while let all = left {
            let first = try await aim(all.command)
            let (part, rest) = isAllowed ? (all, nil) : cutter.next(of: all, in: first.context)
            if !isAllowed { try checkIsKnown(part, of: step, in: first.context) }
            let concern = isAllowed ? nil : concern(of: part, in: first.context)
            // One yes is for the whole step.
            isAllowed = isAllowed || concern != nil
            let asked = concern == nil ? step.command : part.command
            let question = concern != nil || isDoubted ? RiskQuestion(concern, command: asked, aim: first, typed: memory.typed(before: first.context)) : nil
            isDoubted = false
            let last = try await ready(part, first, question, isFirst: all == step)
            await noteBegun(before: part.command)
            try await act(part.command, at: last)
            if let concern { memory.allowed(concern, in: last.context) }
            left = rest
            guard rest != nil else { return }
            // An app reacts to Return as to a key, and to letters more quickly.
            try await settle(.after(part.command.pressesReturn ? .key(KeyChord(.named(.enter))) : part.command))
        }
    }

    func settle(_ moment: SettleMoment) async throws {
        guard isActing else { return }
        try await parts.settling.settle(moment)
        try checkGate()
        guard case let .after(command) = moment else { return }
        // A wait can take long, and so can an app until it is open. Nobody knows who has brought up what comes up then.
        let isWait = if case .wait = command { true } else { false }
        if isWait || command.mayBringSomethingUp { await follow(isWait: isWait || command.standsAlone) }
    }

    func end() async {
        stopWatching()
        guard isActing else { return }
        isActing = false
        await parts.settling.end()
        await parts.listing.work(in: nil)
    }

    // MARK: - What Claude saw

    /// The window may show another tab or chat by now, or lie somewhere else.
    private func isInView(_ command: HandCommand, _ app: FrontApp?) -> Bool {
        if command.hasPixel, let seen {
            guard let app, app.isSame(as: seen), app.frame == nil || seen.frame == nil || app.frame == seen.frame else { return false }
        }
        guard let view else { return true }
        // An element is found wherever its app is.
        guard let app, app.isSame(as: view) else { return !command.needsWhatClaudeSaw }
        // But some apps have one field for the messages of all their chats, so for a text the title counts there as well.
        guard command.needsWhatClaudeSaw || command.isTyping, !hasActed else { return true }
        return isSameByTitle(app.showsSame(as: view), .firstStep)
    }

    private func isSameByTitle(_ isSame: Bool, _ doubt: Doubt) -> Bool { isSame || !doubts.insert(doubt).inserted }

    // MARK: - Watching for a stop

    private func startActing() async throws {
        guard !isActing else { return }
        do { try startWatching() } catch { throw CannotStart(reason: error) }
        isActing = true
        await finishOpening()
        try checkGate()
        await parts.stage.willAct()
        try checkGate()
        // Before anybody listens to the app or asks it for its page.
        let place = if let view { view } else { await parts.listing.inFront() }
        await parts.listing.work(in: place)
        await parts.listing.judges(settings.askBeforeRisky)
        await parts.listing.taskBegins()
        await parts.settling.begin()
    }

    /// Between two steps the mouse is in nobody's way: somebody who sees that it has worked reaches for it. Then the task only stops if
    /// there is anything left to do.
    private func startWatching() throws {
        try parts.watcher.start { [weak self, stop] reason in
            guard let self, reason == .mouse else { return stop.halt(reason) }
            if self.isAsking { return }
            if self.isStepping { stop.halt(reason) } else { self.heldStop = reason }
        }
        isWatching = true
    }

    private func stopWatching() {
        guard isWatching else { return }
        isWatching = false
        parts.watcher.stop()
    }

    // MARK: - Acting

    private func wait(_ seconds: Double?) async throws {
        await show(Aim(), for: .wait(seconds: seconds))
        // Without a number, settling after the step is the wait.
        if let seconds { try await Task.sleep(for: .seconds(seconds)) }
    }

    private func act(_ command: HandCommand, at aim: Aim) async throws {
        try checkGate()
        // Noted first, because it may fail with half of the text typed.
        hasActed = true
        memory.willDo(command, in: aim.context)
        let effect = try await parts.hands.perform(command, aim: aim, mayTakeFront: true, through: stop.gate)
        memory.hasDone(command)
        await moveOn(to: effect, of: command)
    }

    /// Shows and asks. While the user thinks and the companion flies, things move, vanish or turn into something else, so it
    /// aims again right before acting. Looking is quick and safe to repeat. Acting is never repeated.
    private func ready(_ step: HandStep, _ first: Aim, _ question: RiskQuestion?, isFirst: Bool) async throws -> Aim {
        if isFirst {
            // The title in the menu bar says nothing about where the app is.
            if case .menu = step.command {} else { lastPlace = first.end ?? first.point }
            var shown = first
            shown.isAskedAbout = question != nil
            await show(shown, for: step.command)
        }
        if let question { try await ask(question) }
        guard question != nil || step.command.hasTarget else { return first }

        let last = try await aim(step.command)
        guard isStillRight(step, first.context, last.context, question?.concern) else { throw HandsFailure.gone }
        lastPlace = last.end ?? last.point ?? lastPlace
        // What was marked before the question may go now, and the ember is there already.
        if question != nil { await show(last, for: step.command) }
        return last
    }

    /// A yes is for what was asked about, and what has only now become risky was never asked about.
    private func isStillRight(_ step: HandStep, _ first: ActionContext, _ last: ActionContext, _ concern: Concern?) -> Bool {
        let now = settings.askBeforeRisky ? self.concern(of: step, in: last) : nil
        if let concern {
            guard now == concern, last.isSamePlace(as: first), last.hasSameFocus(as: first) else { return false }
            return (concern != .risk(.send) || last.hasSameDraft(as: first)) && isSameByTitle(last.showsSame(as: first), .yes)
        }
        return now == nil && (!step.command.hasPixel || last.isSameThing(as: first))
    }

    // MARK: - Aiming

    private func aim(_ command: HandCommand) async throws -> Aim {
        if case let .key(chord, _) = command, chord.isForMacOSOnly { throw HandsFailure.forMacOSOnly }
        // The same number would mean a place that Claude did not see this time.
        let unseen = Set(screens.map(\.number)).subtracting(pictured)
        guard pictured.isEmpty || unseen.isDisjoint(with: command.pixelScreens) else { throw HandsFailure.noPicture }
        var aim = try await find(command)
        // What the step before has brought up may only be there now.
        if let app = aim.context.app, app.sight != .inFront, await hasMovedOn() { aim = try await find(command) }
        guard isInView(command, aim.context.app) else { throw HandsFailure.gone }
        return Aim(point: aim.point, end: aim.end, label: aim.label, context: memory.adding(to: aim.context))
    }

    /// Tries once more when the screen is quiet: the step before may only now have lit up a button or finished a page.
    private func find(_ command: HandCommand) async throws -> Aim {
        do {
            return try await parts.listing.aim(command, on: screens)
        } catch {
            guard let failure = HandsFailure(stepError: error), failure.mayPass else { throw error }
            try await settle(.endOfTurn)
            return try await parts.listing.aim(command, on: screens)
        }
    }

    private func show(_ aim: Aim, for command: HandCommand) async {
        let stage = parts.stage
        await outcome(within: HandsTiming.flight) { await stage.approach(aim, for: command) }
    }

    // MARK: - Asking

    private func concern(of step: HandStep, in context: ActionContext) -> Concern? {
        let typed = memory.typed(before: context)
        if let risk = RiskJudge.risk(of: step, in: context, typed: typed) { return .risk(risk) }
        return memory.yes.missing(RiskJudge.changes(by: step.command, in: context, typed: typed), asked: settings.asked) {
            RiskJudge.thing(of: step.command, in: context, typed: typed)
        }.map(Concern.change)
    }

    /// Wisp cannot tell what it would do, so Claude has to say it, who sees the thing. That costs a look, and asks the person nothing.
    private func checkIsKnown(_ part: HandStep, of step: HandStep, in context: ActionContext) throws {
        guard step.risk == nil, !step.isSafe else { return }
        if RiskJudge.isUnknown(part.command, in: context) { throw HandsFailure.noName }
        if part.command.pressesReturn, context.line == nil, RiskJudge.isTerminal(context) { throw HandsFailure.unknownLine }
    }

    /// Returns after a yes, once the hand is off the mouse. Meanwhile nothing acts, so the mouse may go to the answer without stopping the
    /// task, and the task's time stands still. Esc stops it as ever.
    private func ask(_ question: RiskQuestion) async throws {
        isAsking = true
        defer { isAsking = false }
        clock.pause()
        let stage = parts.stage
        let answer = await outcome(within: answerTime) { await stage.confirm(question) }
        guard answer == true else {
            let reason: StopReason = answer == nil ? .unanswered : .declined
            // If the task was stopped in the meantime, that reason stays.
            stop.halt(reason)
            throw HandsStopped(reason: reason)
        }
        clock.start()
        try await Task.sleep(for: HandsTiming.afterAnswer)
        try await RestingHand.wait(on: ContinuousClock(), still: parts.watcher.stillness)
    }
}

private extension HandsFailure {
    /// Whether it may be over as soon as the screen is quiet.
    var mayPass: Bool {
        switch self {
        case .gone, .dimmed: return true
        // Listing asks a busy app again by itself, and the others stay as they are.
        case .unreadable, .covered, .offScreen, .noPicture, .noName, .unknownLine, .passwordField, .onlyAsked, .noFocus, .focusLeft, .noSuchApp,
             .noSuchMenu, .refusedAddress, .notAnswering, .windowClosed, .onlyInFront,
             .opensMenu, .theirWindow, .system: return false
        }
    }
}
