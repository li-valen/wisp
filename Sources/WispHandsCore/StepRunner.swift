import CoreGraphics

/// Carries out the steps of one task, one after the other: aims, asks if the step is risky, shows it, acts.
@MainActor
final class StepRunner {
    /// Wisp cannot act at all, as without the permission. No other way that Claude could try would help, so the task ends.
    struct CannotStart: Error { let reason: any Error }

    /// Where the last step acted. Nil when it had no place, such as a key.
    private(set) var lastPlace: CGPoint?
    /// The app and window that keys, menus and pixels are meant for: what Claude saw, or what a step of this reply has brought
    /// to the front since. Nil when that is not known.
    private(set) var view: FrontApp?
    /// Whether something was opened that is not in front yet.
    private(set) var needsLook = false
    private(set) var isActing = false
    private let parts: HandsParts
    private let settings: HandsSettings
    private let stop: TaskStop
    private let clock: TaskClock
    /// Every screen, as in the pictures Claude is looking at.
    private var screens: [ScreenFrame] = []
    /// What this task typed since the last Return, for `RiskJudge`. Never logged.
    private var typed = ""
    /// Whether the step has typed a personal detail. The app may need a moment to show it.
    private var hasFilledIn = false
    /// Whether the last step that was no wait may have brought something to the front.
    private var mayHaveMoved = false
    private var isWatching = false
    /// Says what `view` was, when Claude had to do without the list.
    private var late: EarlyList?

    init(parts: HandsParts, settings: HandsSettings, stop: TaskStop, clock: TaskClock) {
        self.parts = parts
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
        view = look.list.app
        needsLook = false
        mayHaveMoved = false
    }

    /// The list of the first turn is still being read.
    func expect(_ list: EarlyList) { late = list }

    /// Returns once the step is carried out. The caller settles afterwards, so that trouble there does not count as a
    /// failed step: Claude would do it a second time.
    func run(_ step: HandStep) async throws {
        try checkGate()
        lastPlace = nil
        hasFilledIn = false
        try await startActing()
        if case let .wait(seconds) = step.command { return try await wait(seconds) }

        var cutter = StepParts()
        var left: HandStep? = step
        var isAllowed = !settings.askBeforeRisky
        while let all = left {
            let first = try await aim(all.command)
            let (part, rest) = isAllowed ? (all, nil) : cutter.next(of: all, in: first.context)
            let risk = isAllowed ? nil : risk(of: part, in: first.context)
            // One yes is for the whole step.
            isAllowed = isAllowed || risk != nil
            try await act(part.command, at: try await ready(part, first, risk: risk, isFirst: all == step))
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
        // Waiting is mostly for what the step before it has set off.
        if case .wait = command {} else { mayHaveMoved = command.mayBringSomethingUp }
        if mayHaveMoved { view = await parts.listing.inFront() }
    }

    func end() async {
        stopWatching()
        guard isActing else { return }
        isActing = false
        await parts.settling.end()
    }

    // MARK: - Watching for a stop

    private func startActing() async throws {
        guard !isActing else { return }
        do { try startWatching() } catch { throw CannotStart(reason: error) }
        isActing = true
        parts.stage.willAct()
        await parts.listing.judges(settings.askBeforeRisky)
        await parts.settling.begin()
        if view == nil, let late { view = await late.app() }
        late = nil
    }

    private func startWatching() throws {
        try parts.watcher.start { [stop] reason in stop.halt(reason) }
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
        typed += command.typedText
        let effect = try await parts.hands.perform(command, aim: aim, through: stop.gate)
        typed = command.pressesReturn ? command.typedAfterReturn : typed
        needsLook = effect == .notInSight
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
        if risk != nil { return now == risk && last.isSamePlace(as: first) }
        return now == nil && (!step.command.hasPixel || last.isSameThing(as: first))
    }

    // MARK: - Aiming

    private func aim(_ command: HandCommand) async throws -> Aim {
        let aim = try await find(command)
        guard isInView(command, aim.context.app) else { throw HandsFailure.gone }
        hasFilledIn = hasFilledIn || aim.context.hasPersonalDetails
        return Aim(point: aim.point, end: aim.end, label: aim.label, context: aim.context.filledIn(hasFilledIn))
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

    /// The user may have gone to another app while Claude was writing, or another one may have come up by itself.
    private func isInView(_ command: HandCommand, _ app: FrontApp?) -> Bool {
        guard command.needsWhatClaudeSaw, let view else { return true }
        guard let app, app.isSame(as: view) else { return false }
        guard command.hasPixel, let seen = view.frame, let now = app.frame else { return true }
        return now == seen
    }

    private func show(_ aim: Aim, for command: HandCommand) async {
        let stage = parts.stage
        await outcome(within: HandsTiming.flight) { await stage.approach(aim, for: command) }
    }

    // MARK: - Asking

    private func risk(of step: HandStep, in context: ActionContext) -> Risk? {
        RiskJudge.risk(of: step, in: context, typed: typed)
    }

    /// Returns after a yes. Meanwhile nothing acts, so the mouse may move to the answer without stopping the task, and the
    /// task's time stands still.
    private func ask(_ question: RiskQuestion) async throws {
        stopWatching()
        clock.pause()
        let stage = parts.stage
        let answer = await outcome(within: HandsTiming.confirm) { await stage.confirm(question) }
        guard answer == true else {
            // If the task was stopped in the meantime, that reason stays.
            stop.halt(.declined)
            throw HandsStopped(reason: .declined)
        }
        clock.start()
        try await Task.sleep(for: HandsTiming.afterAnswer)
        try startWatching()
    }
}

private extension HandsFailure {
    /// Whether it may be over as soon as the screen is quiet.
    var mayPass: Bool {
        switch self {
        case .gone, .dimmed: return true
        // Listing asks a busy app again by itself, and the others stay as they are.
        case .unreadable, .covered, .offScreen, .passwordField, .noFocus, .focusLeft, .noSuchApp, .noSuchMenu,
             .refusedAddress, .notAnswering, .system: return false
        }
    }
}
