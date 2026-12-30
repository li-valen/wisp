import Foundation

/// Carries out steps that Wisp knows by itself. They go the way of Claude's, with the same look at what is there, the same question before a risky one, the
/// same regard for whoever uses the Mac and the same ways to stop. But there is no picture, no list, no flight and no wait afterwards.
@MainActor
public final class OwnSteps {
    private let parts: HandsParts
    private let limits: HandsLimits
    private let isTask: Bool
    private var current: (stop: TaskStop, work: Task<HandsOutcome, Error>)?
    /// What became of opening something in the last run. Nil if it has come forward by now.
    public private(set) var opened: HandsEffect?

    /// - Parameters:
    ///   - stage: Only gets `willAct` and `confirm`, `lends` and `waits`, and `approach`, which should return at once.
    ///   - limits: Those of a task, or for something that they have asked for a moment ago much less patience.
    ///   - isTask: Whether several steps belong together that were not thought of by the person. Then it waits for the screen after each of them, and
    ///     for the person, as with Claude's, and nothing of it counts as asked for.
    public init(tools: HandsTools, stage: any HandsStage, limits: HandsLimits? = nil, isTask: Bool = false) {
        parts = HandsParts(
            brain: NoBrain(), pictures: NoPictures(), listing: isTask ? tools.listing : PlainListing(listing: tools.listing), hands: tools.hands,
            settling: isTask ? tools.settling : NoSettling(), watcher: tools.watcher, stage: stage, poster: tools.poster, person: tools.person,
            rest: tools.rest
        )
        (self.limits, self.isTask) = (limits ?? (isTask ? .standard : .ownDoing), isTask)
    }

    /// Returns once whatever goes on has let go of the watcher, the workplace and the front. After a stop that can take a moment.
    public func isOver() async { _ = await current?.work.result }

    /// Returns `.done` once all of them are carried out, and what stopped them otherwise. Throws like `HandsLoop.run`, and the `HandsFailure` of a step.
    /// - Parameters:
    ///   - screens: A pixel of a step is one of these. No picture has to belong to them.
    ///   - seen: What the steps were written for. Their numbers and pixels are about it, and its window has to be the same still.
    ///   - isTheirWish: Whether the person has asked for just this. What changes the Mac itself then needs no question. Never for a task.
    ///   - askedAt: When that was. What they have done until then was no sign that they are busy, and what they do from then on is.
    ///   - askedIn: The app and window that were in front then. They may be somewhere else by now, and it was not meant for that. Nil if it is about what is
    ///     in front now.
    ///   - earlier: Returns once whatever used the same tools before has let go of them.
    ///   - onAct: Called right before each step is done, and never for one that they say no to.
    ///   - onStep: Called after each step, with the app and window that the next one is about.
    ///   - steps: Gets the app and window that they are about. Called once more if they had to wait.
    public func run(
        on screens: [ScreenFrame], seen: ScreenLook? = nil, asksBeforeRisky: Bool, isTheirWish: Bool = true, askedAt: ContinuousClock.Instant = .now,
        askedIn: FrontApp? = nil, after earlier: @escaping @MainActor () async -> Void = {}, onAct: @escaping @MainActor @Sendable () -> Void = {},
        onStep: @escaping @MainActor (FrontApp?) -> Void = { _ in }, _ steps: @escaping @MainActor (FrontApp?) async -> [HandStep]
    ) async throws -> HandsOutcome {
        let before = current
        before?.stop.halt(.app)
        let stop = TaskStop(gate: InputGate(poster: parts.poster, rest: parts.rest))
        let hands = OpeningHands(hands: parts.hands, onAct: onAct) { [weak self] in self?.opened = $0 }
        let settings = isTask || !isTheirWish ? HandsSettings.forSomebodyElse(asksBeforeRisky: asksBeforeRisky) : .ownDoing(asksBeforeRisky: asksBeforeRisky)
        // Whoever has not looked first knows nothing of what the person does just now.
        let isBlind = isTask && seen == nil, askedAt = isBlind ? askedAt - HandsTiming.rest : askedAt
        let clock = TaskClock(limit: limits.time, stop: stop)
        let own = isTask ? parts : parts.with(hands, parts.person.asking(at: askedAt))
        let runner = StepRunner(parts: own, settings: settings, limits: limits, stop: stop, clock: clock)
        runner.canLookAgain = false
        let work = Task {
            _ = await before?.work.result
            await earlier()
            opened = nil
            clock.start()
            return try await ShortDoing.$isOn.withValue(!isTask) {
                try await ending(runner, stop, clock) {
                    if isTask { await parts.listing.begin() }
                    if let seen { await parts.listing.adopt(seen.list) }
                    let app = await place(askedIn)
                    runner.begin(on: seen ?? ScreenLook(pictures: [], screens: screens, list: ElementList(app: app, elements: []), takenAt: askedAt))
                    try await carryOut(steps, in: app, by: runner, onStep)
                }
            }
        }
        stop.cancels(work)
        current = (stop, work)
        defer { if current?.stop === stop { current = nil } }
        let outcome = try await withTaskCancellationHandler { try await work.value } onCancel: { stop.halt(.app) }
        // Being cancelled is not something to report.
        if outcome == .stopped(.app) { try Task.checkCancellation() }
        return outcome
    }

    /// The app and window that all of it is about.
    private func place(_ askedIn: FrontApp?) async -> FrontApp? {
        let front = await parts.listing.workplace()
        guard let askedIn, let front, !front.isIn(sameWindowAs: askedIn) else { return front }
        await parts.listing.work(in: askedIn)
        let place = await parts.listing.workplace()
        await parts.listing.work(in: nil)
        return place ?? front
    }

    private func carryOut(
        _ make: @MainActor (FrontApp?) async -> [HandStep], in app: FrontApp?, by runner: StepRunner, _ onStep: @MainActor (FrontApp?) -> Void
    ) async throws {
        var steps = await make(app)
        // Where the pointer is may be another place by then.
        if !isTask, let first = steps.first, try await runner.letsThemFinish(before: first.command) { steps = await make(app) }
        for (index, step) in steps.enumerated() {
            if isTask, !step.command.standsAlone {
                if runner.needsLook { throw StepRunner.HasToLook(isTheirDoing: false) }
                if try await runner.makeRoom() { throw StepRunner.HasToLook() }
            }
            try await runner.run(step)
            // It is done, also if they stop it now.
            defer { onStep(runner.view) }
            let isLast = index == steps.count - 1
            if isTask || !isLast { try await runner.settle(isLast ? .endOfTurn : .after(step.command)) }
        }
        if await runner.showWhatWasOpened() { opened = nil }
    }

    private func ending(_ runner: StepRunner, _ stop: TaskStop, _ clock: TaskClock, _ work: () async throws -> Void) async throws -> HandsOutcome {
        var failure: (any Error)?
        do { try await work() } catch { failure = Self.reason(for: error) }
        let reason = stop.gate.stopReason
        clock.pause()
        stop.shut(.app)
        await runner.end()
        if let error = stop.releaseError { throw error }
        guard let failure else { return .done("") }
        // After a stop, every error is only a sign of it.
        if let reason { return .stopped(reason) }
        if failure is StepRunner.WindowIsInUse { return .gaveUp(.busy) }
        throw failure
    }

    private static func reason(for error: any Error) -> any Error {
        switch error {
        case let error as StepRunner.CannotStart: error.reason
        case let look as StepRunner.HasToLook: look.isTheirDoing ? HandsFailure.usedByThem : HandsFailure.notThereYet
        default: error
        }
    }
}

extension HandsFailure {
    /// For steps that nobody can write anew right away, as Claude does after another look.
    public static let usedByThem = HandsFailure.system("the person has used that window since: look what is there now")
    public static let notThereYet = HandsFailure.system("something else has come up, or what was opened is not there yet: look first")
}

extension HandsLimits {
    /// Whoever has said "new tab" does not want it to happen half a minute later.
    static let ownDoing = HandsLimits(patience: HandsTiming.waitNote)
}

private extension HandsParts {
    func with(_ hands: any HandsActing, _ person: Person) -> HandsParts {
        HandsParts(
            brain: brain, pictures: pictures, listing: listing, hands: hands, settling: settling, watcher: watcher, stage: stage, poster: poster,
            person: person, rest: rest
        )
    }
}

/// Passes on what a step needs. The page of an app is not asked for: that can take 300 ms, and some apps act differently from then on.
private struct PlainListing: ElementListing {
    let listing: any ElementListing

    func begin() async { await listing.begin() }
    func read() async throws -> ElementList { .nothing }
    func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim { try await listing.aim(command, on: screens) }
    func number(of name: String, for command: HandCommand) async throws -> ElementID { try await listing.number(of: name, for: command) }
    func inFront() async -> FrontApp? { await listing.inFront() }
    func judges(_ asksBeforeRisky: Bool) async { await listing.judges(asksBeforeRisky) }
    func workplace() async -> FrontApp? { await listing.workplace() }
    func work(in app: FrontApp?) async { await listing.work(in: app) }
    func sight() async -> Sight { await listing.sight() }
    func lastSight() async -> Sight { await listing.lastSight() }
    func isUsed() async -> Bool { await listing.isUsed() }
    func canBeSeen() async -> Bool { await listing.canBeSeen() }
    func hasVisited(since moment: ContinuousClock.Instant) async -> Bool { await listing.hasVisited(since: moment) }
    func hasTyped(since moment: ContinuousClock.Instant) async -> Bool { await listing.hasTyped(since: moment) }
    func namedWindow() async -> Int? { await listing.namedWindow() }
    func staysInTab() async -> Bool { await listing.staysInTab() }
    // Nobody lists anything here, and a page that has to be asked for it is not.
    func preview(isNew: Bool) async throws -> ElementList { .nothing }
    func adopt(_ list: ElementList) async {}
    func taskBegins() async {}
}

private struct NoBrain: HandsBrain {
    func reply(to turn: HandsTurn) throws -> AsyncThrowingStream<String, Error> { throw CancellationError() }
}

private struct NoPictures: PictureTaking {
    func pictures(of screen: Int?) -> [HandsPicture] { [] }
}

private struct NoSettling: ScreenSettling {
    func begin() {}
    func settle(_ moment: SettleMoment) {}
    func end() {}
}
