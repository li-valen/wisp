import CoreGraphics

/// Carries out the steps of one task, one after the other: aims, asks if the step is risky, shows it, acts.
@MainActor
final class StepRunner {
    /// Wisp cannot act at all, as without the permission. No other way that Claude could try would help, so the task ends.
    struct CannotStart: Error { let reason: any Error }

    /// Nothing of the step was done yet, and the person has used the window meanwhile. That is no failure, but Claude has to see it first.
    struct HasToLook: Error {}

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
    let limits: HandsLimits
    let stop: TaskStop
    let clock: TaskClock
    private let settings: HandsSettings
    /// Every screen, as in the pictures Claude is looking at.
    private var screens: [ScreenFrame] = []
    /// The numbers of those that Claude got a picture of this time. Nil if it knows them all, because nothing on them has changed.
    private var pictured: Set<Int>?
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
    /// What the person has done meanwhile, as far as steps have to know it.
    var theirs: TheirDoing
    /// Whether the last replies ended because they use the window. Then Wisp says at once that it waits, and waits for longer.
    var isOftenDisturbed = false
    private var memory = StepMemory()
    private var isWatching = false
    /// The last step that chose from a pop-up, as Claude wrote it, and what it came to.
    private var chosen: (command: HandCommand, meaning: HandCommand)?
    /// What the list of the first turn still has to do, if the question went out without waiting for it.
    private var opening: Opening?

    struct Opening {
        /// Done once the numbers of the last task are forgotten.
        let isReady: Task<Void, Never>
        /// Says what was in front, when Claude had to do without the list.
        let late: EarlyList?
    }

    init(
        parts: HandsParts, settings: HandsSettings, limits: HandsLimits, stop: TaskStop, clock: TaskClock,
        now: @escaping @Sendable () -> ContinuousClock.Instant = { .now }
    ) {
        self.parts = parts
        self.now = now
        self.limits = limits
        self.settings = settings
        self.stop = stop
        self.clock = clock
        theirs = TheirDoing(at: now(), clipboard: parts.person.clipboard())
    }

    func checkGate() throws {
        try stop.gate.check()
    }

    /// Call it before the first step of each reply, with what Claude answers to.
    func begin(on look: ScreenLook) {
        screens = look.screens
        pictured = look.pictures.isEmpty && !look.isBlind ? nil : Set(look.pictures.map(\.screen.number))
        (view, seen) = (look.list.app, look.list.app)
        (needsLook, begun, hasActed) = (false, nil, false)
        theirs = theirs.seen(at: look.takenAt)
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
    func run(_ step: HandStep) async throws {
        try checkGate()
        do { try await carryOut(step) } catch HandsFailure.gone {
            throw await parts.listing.sight() == .closed ? HandsFailure.windowClosed : .gone
        }
    }

    private func carryOut(_ step: HandStep) async throws {
        lastPlace = nil
        memory.stepBegins()
        try await startActing()
        if case let .wait(seconds) = step.command { return try await wait(seconds) }

        var cutter = StepParts()
        var left: HandStep? = step
        var isAllowed = !settings.askBeforeRisky
        while let all = left {
            let first = try await aim(all.command)
            let (part, rest) = isAllowed ? (all, nil) : cutter.next(of: all, in: first.context)
            if !isAllowed { try checkIsKnown(part, of: step, in: first.context) }
            let risk = isAllowed ? nil : risk(of: part, in: first.context)
            // One yes is for the whole step.
            isAllowed = isAllowed || risk != nil
            let last = try await ready(part, first, risk: risk, isFirst: all == step)
            let done = try await act(part, last, risk: risk, isFirst: all == step)
            if let risk { memory.allowed(risk, in: done.context) }
            left = rest
            guard rest != nil else { return }
            // An app reacts to Return as to a key, and to letters more quickly.
            try await settle(.after(part.command.pressesReturn ? .key(KeyChord(.named(.enter))) : part.command))
        }
    }

    func settle(_ moment: SettleMoment) async throws {
        guard isActing else { return }
        guard case let .after(written) = moment else {
            try await parts.settling.settle(moment)
            return try checkGate()
        }
        let command = chosen.flatMap { $0.command == written ? $0.meaning : nil } ?? written
        try await parts.settling.settle(.after(command))
        try checkGate()
        if command.mayCopy { theirs = theirs.copied(parts.person.clipboard(), at: now()) }
        // A wait can take long, and so can an app until it is open. Nobody knows who has brought up what comes up then.
        let isWait = if case .wait = command { true } else { false }
        if isWait || command.mayBringSomethingUp { await follow(isWait: isWait || command.standsAlone) }
    }

    func end() async {
        stopWatching()
        parts.stage.waits(for: nil)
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

    func startActing() async throws {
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

    private func startWatching() throws {
        try parts.watcher.start { [stop] in stop.halt($0) }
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

    /// Returns where that was in the end: a step that needs the person's hands waits for them, and meanwhile things move.
    private func act(_ step: HandStep, _ first: Aim, risk: Risk?, isFirst: Bool) async throws -> Aim {
        let begin = now()
        var aim = first
        while true {
            do {
                try await perform(step.command, at: aim)
                return aim
            } catch is NeedsHands { try await waitForHands(since: begin, orThrow: step.command.standsAlone ? .theirWindow : .onlyInFront) }
            // To what is only opened, it makes no difference what they do there.
            if !step.command.standsAlone, await haveUsedWindow(since: begin) {
                (theirs, needsLook) = (theirs.withCursor(isTheirs: true), true)
                throw isFirst ? HasToLook() : HandsFailure.interrupted
            }
            aim = try await self.aim(step.command)
            // As after a yes: it may have taken a minute.
            guard isStillRight(step, first.context, aim.context, risk) else { throw HandsFailure.gone }
            lastPlace = aim.end ?? aim.point ?? lastPlace
        }
    }

    private func perform(_ command: HandCommand, at aim: Aim) async throws {
        try checkGate()
        let before = (memory, hasActed, begun), mayTakeFront = await mayTakeFront(for: command)
        let isBehind = (aim.context.app?.sight ?? .inFront) != .inFront, meaning = command.meaning(in: aim.context)
        chosen = meaning == command ? nil : (command, meaning)
        await noteBegun(before: meaning, isElsewhere: command.standsAlone ? !mayTakeFront : nil, isBehind: isBehind)
        // Noted first, because it may fail with half of the text typed.
        hasActed = true
        memory.willDo(meaning, in: aim.context)
        let effect: HandsEffect
        do {
            // Not while an app starts: Stop has to take a click then.
            effect = try await lending(mayTakeFront && !command.standsAlone, for: aim) {
                try await parts.hands.perform(command, aim: aim, mayTakeFront: mayTakeFront, through: stop.gate)
            }
        } catch let error as NeedsHands {
            (memory, hasActed, begun) = before  // nothing of it has arrived anywhere
            throw error
        }
        memory.hasDone(meaning)
        if meaning.placesCursor { theirs = theirs.withCursor(isTheirs: false) }
        isOftenDisturbed = false
        parts.stage.waits(for: nil)
        await moveOn(to: effect, of: command)
    }

    /// Asks and shows. While the user thinks and the companion flies, things move, vanish or turn into something else, so it
    /// aims again right before acting. Looking is quick and safe to repeat. Acting is never repeated.
    private func ready(_ step: HandStep, _ first: Aim, risk: Risk?, isFirst: Bool) async throws -> Aim {
        if let risk { try await ask(RiskQuestion(risk: risk, command: step.command, aim: first)) }
        if isFirst {
            // The title in the menu bar says nothing about where the app is.
            if case .menu = step.command {} else { lastPlace = first.end ?? first.point }
            await show(first, for: step.command)
        }
        guard risk != nil || step.command.hasTarget else { return first }

        let last = try await aim(step.command)
        guard isStillRight(step, first.context, last.context, risk) else { throw HandsFailure.gone }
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
        if case let .key(chord, _) = command, chord.isForMacOSOnly { throw HandsFailure.forMacOSOnly }
        // The same number would mean a place that Claude did not see this time.
        let unseen = pictured.map(Set(screens.map(\.number)).subtracting) ?? []
        guard unseen.isDisjoint(with: command.pixelScreens) else { throw HandsFailure.noPicture }
        var aim = try await find(command)
        // What the step before has brought up may only be there now.
        if let app = aim.context.app, app.sight != .inFront, await hasMovedOn() { aim = try await find(command) }
        guard isInView(command, aim.context.app) else { throw HandsFailure.gone }
        try checkIsOurs(command.meaning(in: aim.context), aim.context)
        return Aim(point: aim.point, end: aim.end, label: aim.label, context: memory.adding(to: aim.context))
    }

    /// Tries once more when the screen is quiet: the step before may only now have lit up a button or finished a page.
    private func find(_ command: HandCommand) async throws -> Aim {
        do {
            return try await parts.listing.aim(command, on: screens)
        } catch {
            guard let failure = HandsFailure(stepError: error) else { throw error }
            if failure == .offScreen, let element = command.element, try await parts.hands.bringIntoSight(element, through: stop.gate) {
                return try await parts.listing.aim(command, on: screens)
            }
            guard failure.mayPass else { throw error }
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

    /// Returns after a yes. Meanwhile the task's time stands still, and Esc stops it as ever.
    private func ask(_ question: RiskQuestion) async throws {
        let hasGoneOn = await hasGoneOn()
        clock.pause()
        let stage = parts.stage
        let hands = parts.hands
        let answer = await outcome(within: limits.answer) { await stage.confirm(question) { await hands.comeForward() } }
        guard answer == true else {
            let reason: StopReason = answer == nil ? .unanswered : .declined
            // If the task was stopped in the meantime, that reason stays.
            stop.halt(reason)
            throw HandsStopped(reason: reason)
        }
        clock.start()
        // The click on it is no sign that they do something else, and what they did before it was no secret to them.
        theirs = theirs.answered(at: now(), hadGoneOn: hasGoneOn)
    }
}

private extension HandsFailure {
    /// Whether it may be over as soon as the screen is quiet.
    var mayPass: Bool {
        switch self {
        case .gone, .dimmed: return true
        // Listing asks a busy app again by itself, and the others stay as they are.
        case .unreadable, .covered, .offScreen, .noPicture, .noName, .unknownLine, .passwordField, .noFocus, .focusLeft, .noSuchApp,
             .noSuchMenu, .refusedAddress, .notAnswering, .windowClosed, .onlyInFront,
             .opensMenu, .interrupted, .theirCursor, .theirClipboard, .theirWindow, .system: return false
        }
    }
}
