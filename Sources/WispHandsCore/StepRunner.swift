import CoreGraphics

/// Carries out the steps of one task, one after the other: aims, asks if the step is risky, shows it, acts.
@MainActor
final class StepRunner {
    /// After a yes: the question has to go away, the app gets the keyboard back, and the hand comes to rest. Moves count
    /// as a stop when three come within this time.
    static let afterAnswer: Duration = .milliseconds(250)

    /// Every screen, as in the pictures Claude is looking at.
    var screens: [ScreenFrame] = []
    /// Where the last step acted. Nil when it had no place, such as a key.
    private(set) var lastPlace: CGPoint?
    private let parts: HandsParts
    private let settings: HandsSettings
    private let stop: TaskStop
    private let clock: TaskClock
    /// What this task typed since the last Return, for `RiskJudge`. Never logged.
    private var typed = ""
    private var isActing = false
    private var isWatching = false

    init(parts: HandsParts, settings: HandsSettings, stop: TaskStop, clock: TaskClock) {
        self.parts = parts
        self.settings = settings
        self.stop = stop
        self.clock = clock
    }

    func checkGate() throws {
        try stop.gate.check()
    }

    /// Returns once the step is carried out. The caller settles afterwards, so that trouble there does not count as a
    /// failed step: Claude would do it a second time.
    func run(_ step: HandStep) async throws {
        try checkGate()
        lastPlace = nil
        try await startActing()
        if case let .wait(seconds) = step.command { return try await wait(seconds) }

        let aim = try await ready(step)
        try checkGate()
        // Noted first, because it may fail with half of the text typed.
        typed += step.command.typedText
        try await parts.hands.perform(step.command, aim: aim, through: stop.gate)
        typed = step.command.pressesReturn ? step.command.typedAfterReturn : typed
    }

    func settle(_ moment: SettleMoment) async throws {
        guard isActing else { return }
        try await parts.settling.settle(moment)
        try checkGate()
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
        try startWatching()
        isActing = true
        await parts.settling.begin()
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

    // MARK: - Getting ready

    private func wait(_ seconds: Double?) async throws {
        await show(Aim(), for: .wait(seconds: seconds))
        // Without a number, settling after the step is the wait.
        if let seconds { try await Task.sleep(for: .seconds(seconds)) }
    }

    /// Aims, asks and shows. While the user thinks and the companion flies, things move, vanish or turn into something
    /// else, so it aims again right before acting. Looking is quick and safe to repeat. Acting is never repeated.
    private func ready(_ step: HandStep) async throws -> Aim {
        let first = try await aim(step.command)
        let risk = risk(of: step, aim: first)
        if let risk { try await ask(RiskQuestion(risk: risk, command: step.command, aim: first)) }
        lastPlace = first.end ?? first.point
        await show(first, for: step.command)
        guard risk != nil || step.command.hasTarget else { return first }

        let last = try await aim(step.command)
        // A yes is for what was asked about, and what has only now become risky was never asked about.
        let isStillFine = risk == nil ? self.risk(of: step, aim: last) == nil : last.context == first.context
        guard isStillFine else { throw HandsFailure.gone }
        lastPlace = last.end ?? last.point
        return last
    }

    /// Tries once more when the screen is quiet: the step before may only now have lit up a button or finished a page.
    private func aim(_ command: HandCommand) async throws -> Aim {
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

    private func risk(of step: HandStep, aim: Aim) -> Risk? {
        guard settings.askBeforeRisky else { return nil }
        return RiskJudge.risk(of: step, in: aim.context, typed: typed)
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
        try await Task.sleep(for: Self.afterAnswer)
        try startWatching()
    }
}

private extension HandsFailure {
    /// Whether it may be over as soon as the screen is quiet.
    var mayPass: Bool {
        switch self {
        case .gone, .dimmed: return true
        // Listing asks a busy app again by itself, and the others stay as they are.
        case .unreadable, .covered, .offScreen, .passwordField, .noFocus, .noSuchApp, .noSuchMenu, .refusedAddress,
             .notAnswering, .system: return false
        }
    }
}
