/// Carries out steps that Wisp knows by itself. They go the way of Claude's, with the same look at what is there, the same question before a risky one
/// and the same ways to stop, but there is no picture, no list, no flight and no wait afterwards.
@MainActor
public final class OwnSteps {
    private let parts: HandsParts
    private let limits: HandsLimits
    /// Whoever uses the Mac. Only what is opened goes by it.
    private let person: Person
    private let isTask: Bool
    private var current: (stop: TaskStop, work: Task<HandsOutcome, Error>)?
    /// What became of opening something in the last run.
    public private(set) var opened: HandsEffect?

    /// - Parameters:
    ///   - stage: Only gets `willAct` and `confirm`, and `approach`, which should return at once.
    ///   - isTask: Whether several steps belong together that were not thought of by the person. Then it waits for the screen after each of them, and
    ///     for the person, as with Claude's, and nothing of it counts as asked for.
    public init(tools: HandsTools, stage: any HandsStage, limits: HandsLimits = .standard, isTask: Bool = false) {
        parts = HandsParts(
            brain: NoBrain(), pictures: NoPictures(), listing: isTask ? tools.listing : PlainListing(listing: tools.listing), hands: tools.hands,
            settling: isTask ? tools.settling : NoSettling(),
            // The hand has just let go of the keys, and it is their own wish: nothing waits for it to rest.
            watcher: tools.watcher, stage: stage, poster: tools.poster, person: isTask ? tools.person : .away
        )
        (self.limits, self.isTask) = (limits, isTask)
        person = tools.person
    }

    /// Returns `.done` once all of them are carried out, and what stopped them otherwise. Throws like `HandsLoop.run`, and the `HandsFailure` of a step.
    /// - Parameters:
    ///   - screens: A pixel of a step is one of these. No picture has to belong to them.
    ///   - seen: What the steps were written for. Their numbers and pixels are about it, and its window has to be the same still.
    ///   - isTheirWish: Whether the person has asked for just this. What changes the Mac itself then needs no question. Never for a task.
    ///   - askedAt: When that was. An app only comes to the front if they have touched nothing since. A task brings it there as Claude's do.
    ///   - earlier: Returns once whatever used the same tools before has let go of them.
    ///   - onAct: Called right before each step is done, and never for one that they say no to.
    ///   - onStep: Called after each step, with the app and window that the next one is about.
    ///   - steps: Gets the app in front.
    public func run(
        on screens: [ScreenFrame], seen: ScreenLook? = nil, asksBeforeRisky: Bool, isTheirWish: Bool = true, askedAt: ContinuousClock.Instant = .now,
        after earlier: @escaping @MainActor () async -> Void = {}, onAct: @escaping @MainActor @Sendable () -> Void = {},
        onStep: @escaping @MainActor (FrontApp?) -> Void = { _ in }, _ steps: @escaping @MainActor (FrontApp?) async -> [HandStep]
    ) async throws -> HandsOutcome {
        let before = current
        before?.stop.halt(.app)
        let stop = TaskStop(gate: InputGate(poster: parts.poster))
        let hands = OpeningHands(hands: parts.hands, person: person, askedAt: askedAt, onAct: onAct) { [weak self] in self?.opened = $0 }
        let settings = isTask || !isTheirWish ? HandsSettings(askBeforeRisky: asksBeforeRisky) : .ownDoing(asksBeforeRisky: asksBeforeRisky)
        let work = Task {
            _ = await before?.work.result
            await earlier()
            opened = nil
            return try await carryOut(steps, on: screens, seen, settings, isTask ? parts : parts.with(hands: hands), onStep, stop)
        }
        stop.cancels(work)
        current = (stop, work)
        defer { if current?.stop === stop { current = nil } }
        let outcome = try await withTaskCancellationHandler { try await work.value } onCancel: { stop.halt(.app) }
        // Being cancelled is not something to report.
        if outcome == .stopped(.app) { try Task.checkCancellation() }
        return outcome
    }

    private func carryOut(
        _ steps: @MainActor (FrontApp?) async -> [HandStep], on screens: [ScreenFrame], _ seen: ScreenLook?, _ settings: HandsSettings,
        _ parts: HandsParts, _ onStep: @MainActor (FrontApp?) -> Void, _ stop: TaskStop
    ) async throws -> HandsOutcome {
        let clock = TaskClock(limit: limits.time, stop: stop)
        let runner = StepRunner(parts: parts, settings: settings, limits: limits, stop: stop, clock: clock)
        clock.start()
        var failure: (any Error)?
        do {
            // The windows of the last question would refuse a click as gone.
            await parts.listing.begin()
            if let seen { await parts.listing.adopt(seen.list) }
            let app = await parts.listing.workplace()
            let steps = await steps(app)
            runner.begin(on: seen ?? ScreenLook(pictures: [], screens: screens, list: ElementList(app: app, elements: [])))
            for (index, step) in steps.enumerated() {
                try await runner.run(step)
                // It is done, also if they stop it now.
                defer { onStep(runner.view) }
                let isLast = index == steps.count - 1
                if isTask || !isLast { try await runner.settle(isLast ? .endOfTurn : .after(step.command)) }
            }
        } catch { failure = (error as? StepRunner.CannotStart)?.reason ?? error }
        let reason = stop.gate.stopReason
        clock.pause()
        stop.shut(.app)
        await runner.end()
        if let error = stop.releaseError { throw error }
        guard let failure else { return .done("") }
        // After a stop, every error is only a sign of it.
        guard let reason else { throw failure }
        return .stopped(reason)
    }
}

private extension HandsParts {
    func with(hands: any HandsActing) -> HandsParts {
        HandsParts(
            brain: brain, pictures: pictures, listing: listing, hands: hands, settling: settling, watcher: watcher, stage: stage, poster: poster,
            person: person
        )
    }
}

/// Passes on what a step needs. The page of an app is not asked for: that can take 300 ms, and some apps act differently from then on.
private struct PlainListing: ElementListing {
    let listing: any ElementListing

    func begin() async { await listing.begin() }
    func read() async throws -> ElementList { .nothing }
    func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim { try await listing.aim(command, on: screens) }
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
