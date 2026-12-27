import CoreGraphics
import WispCore

/// Carries out the steps of one task, one after the other: aims, asks if the step is risky, shows it, acts.
@MainActor
final class StepRunner {
    /// Wisp cannot act at all, as without the permission. No other way that Claude could try would help, so the task ends.
    struct CannotStart: Error { let reason: any Error }

    /// Where the last step acted. Nil when it had no place, such as a key.
    private(set) var lastPlace: CGPoint?
    /// The app and window that keys and menus are meant for: what Claude saw, or what a step of this reply has brought
    /// to the front since. Nil when that is not known.
    private(set) var view: FrontApp?
    /// Whether something was opened that is not in front yet, or something has come up that Claude has not seen.
    private(set) var needsLook = false
    private(set) var isActing = false
    private let parts: HandsParts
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
    /// Whether what Claude saw was in front right before the step. A button can be pressed behind another app.
    private var wasInFront = true
    /// Whether the last step that was no wait may have brought something to the front.
    private var mayHaveMoved = false
    private var memory = StepMemory()
    private var isWatching = false
    /// Whether a step is on its way right now. The mouse only gets in the way of one.
    private var isStepping = false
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

    init(parts: HandsParts, settings: HandsSettings, answerTime: Duration, stop: TaskStop, clock: TaskClock) {
        self.parts = parts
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
        (needsLook, mayHaveMoved, hasActed) = (false, false, false)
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
            let risk = isAllowed ? nil : risk(of: part, in: first.context)
            // One yes is for the whole step.
            isAllowed = isAllowed || risk != nil
            let question = risk != nil || isDoubted ? RiskQuestion(risk: risk, command: risk == nil ? step.command : part.command, aim: first) : nil
            isDoubted = false
            let last = try await ready(part, first, question, isFirst: all == step)
            await noteFront(before: part.command)
            try await act(part.command, at: last)
            if let risk { memory.allowed(risk, in: last.context) }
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
        var isWait = false
        if case .wait = command { isWait = true } else { mayHaveMoved = command.mayBringSomethingUp }
        if mayHaveMoved { lookInFront(await parts.listing.inFront(), isExpected: !isWait && !command.standsAlone) }
    }

    func end() async {
        stopWatching()
        guard isActing else { return }
        isActing = false
        await parts.settling.end()
    }

    // MARK: - What is in front

    /// What the step has brought up is where the next one belongs. Not if the person was in another app already: a button that was pressed
    /// behind it changes nothing there. And not what comes up during a wait, which can take long, or after an app was opened: nobody knows who
    /// brought it, so Claude looks first. If nobody can say what is in front, as while an app quits, it is still about what Claude saw.
    private func lookInFront(_ now: FrontApp?, isExpected: Bool) {
        guard let now else { return }
        let isSame = view.map(now.isSame) ?? true
        guard isSame || wasInFront else { return }
        if !isExpected, !isSame { needsLook = true }
        view = now
    }

    /// Keys, menus and pixels were compared with what is in front when they were aimed. An element is found wherever it is.
    private func noteFront(before command: HandCommand) async {
        wasInFront = true
        guard command.mayBringSomethingUp, !command.standsAlone, !command.needsWhatClaudeSaw, let view,
              let front = await parts.listing.inFront() else { return }
        wasInFront = front.isSame(as: view)
    }

    /// The user may have gone to another app, tab or chat while Claude was writing, or another one may have come up by itself.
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
        await parts.listing.judges(settings.askBeforeRisky)
        await parts.listing.taskBegins()
        await parts.settling.begin()
    }

    /// Between two steps the mouse is in nobody's way: somebody who sees that it has worked reaches for it. Then the task only stops if
    /// there is anything left to do.
    private func startWatching() throws {
        try parts.watcher.start { [weak self, stop] reason in
            guard let self, reason == .mouse, !self.isStepping else { return stop.halt(reason) }
            self.heldStop = reason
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
        let effect = try await parts.hands.perform(command, aim: aim, through: stop.gate)
        memory.hasDone(command)
        needsLook = effect == .notInSight
        // What was opened is in front now. The screen can take seconds to settle, and by then somebody may have gone elsewhere.
        if command.standsAlone, !needsLook { view = await parts.listing.inFront() ?? view }
    }

    /// Asks and shows. While the user thinks and the companion flies, things move, vanish or turn into something else, so it
    /// aims again right before acting. Looking is quick and safe to repeat. Acting is never repeated.
    private func ready(_ step: HandStep, _ first: Aim, _ question: RiskQuestion?, isFirst: Bool) async throws -> Aim {
        if let question { try await ask(question) }
        if isFirst {
            // The title in the menu bar says nothing about where the app is.
            if case .menu = step.command {} else { lastPlace = first.end ?? first.point }
            await show(first, for: step.command)
        }
        guard question != nil || step.command.hasTarget else { return first }

        let last = try await aim(step.command)
        guard isStillRight(step, first.context, last.context, question?.risk) else { throw HandsFailure.gone }
        lastPlace = last.end ?? last.point ?? lastPlace
        return last
    }

    /// A yes is for what was asked about, and what has only now become risky was never asked about.
    private func isStillRight(_ step: HandStep, _ first: ActionContext, _ last: ActionContext, _ risk: Risk?) -> Bool {
        let now = settings.askBeforeRisky ? self.risk(of: step, in: last) : nil
        if let risk {
            guard now == risk, last.isSamePlace(as: first), last.hasSameFocus(as: first) else { return false }
            return (risk != .send || last.hasSameDraft(as: first)) && isSameByTitle(last.showsSame(as: first), .yes)
        }
        return now == nil && (!step.command.hasPixel || last.isSameThing(as: first))
    }

    // MARK: - Aiming

    private func aim(_ command: HandCommand) async throws -> Aim {
        // The same number would mean a place that Claude did not see this time.
        let unseen = Set(screens.map(\.number)).subtracting(pictured)
        guard pictured.isEmpty || unseen.isDisjoint(with: command.pixelScreens) else { throw HandsFailure.noPicture }
        let aim = try await find(command)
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

    private func risk(of step: HandStep, in context: ActionContext) -> Risk? {
        RiskJudge.risk(of: step, in: context, typed: memory.typed(before: context))
    }

    /// Wisp cannot tell what it would do, so Claude has to say it, who sees the thing. That costs a look, and asks the person nothing.
    private func checkIsKnown(_ part: HandStep, of step: HandStep, in context: ActionContext) throws {
        guard step.risk == nil, !step.isSafe else { return }
        if RiskJudge.isUnknown(part.command, in: context) { throw HandsFailure.noName }
        if part.command.pressesReturn, context.line == nil, RiskJudge.isTerminal(context) { throw HandsFailure.unknownLine }
    }

    /// Returns after a yes, once the hand is off the mouse. Meanwhile nothing acts, so the mouse may move to the answer without stopping the
    /// task, and the task's time stands still.
    private func ask(_ question: RiskQuestion) async throws {
        stopWatching()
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
        try startWatching()
    }
}

private extension HandsFailure {
    /// Whether it may be over as soon as the screen is quiet.
    var mayPass: Bool {
        switch self {
        case .gone, .dimmed: return true
        // Listing asks a busy app again by itself, and the others stay as they are.
        case .unreadable, .covered, .offScreen, .noPicture, .noName, .unknownLine, .passwordField, .onlyAsked, .noFocus, .focusLeft, .noSuchApp,
             .noSuchMenu, .refusedAddress, .notAnswering, .system: return false
        }
    }
}
