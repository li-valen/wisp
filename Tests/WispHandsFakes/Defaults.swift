import WispHandsCore

// What stand-ins do not need. Only the tests see these: in the app a part that wraps the hands or their listing has to pass everything on, and with
// defaults there nobody would notice if it does not. The compiler does.

extension ElementListing {
    public func number(of name: String, for command: HandCommand) async throws -> ElementID { throw HandsFailure.notThere }
    public func inFront() async -> FrontApp? { nil }
    public func workplace() async -> FrontApp? { await inFront() }
    public func work(in app: FrontApp?) async {}
    public func sight() async -> Sight { .inFront }
    public func lastSight() async -> Sight { await sight() }
    public func isUsed() async -> Bool { await sight() == .inFront }
    public func canBeSeen() async -> Bool { true }
    public func hasVisited(since moment: ContinuousClock.Instant) async -> Bool { false }
    public func hasTyped(since moment: ContinuousClock.Instant) async -> Bool { false }
    public func namedWindow() async -> Int? { nil }
    public func staysInTab() async -> Bool { false }
    public func judges(_ asksBeforeRisky: Bool) async {}
    public func taskBegins() async {}
    // For those whose numbers never change.
    public func preview(isNew: Bool) async throws -> ElementList {
        if isNew { await begin() }
        return try await read()
    }
    public func adopt(_ list: ElementList) async {}
}

extension HandsActing {
    public func perform(_ command: HandCommand, aim: Aim, mayTakeFront: Bool, through gate: InputGate) async throws -> HandsEffect {
        try await perform(command, aim: aim, through: gate)
    }

    public func giveFront(to app: FrontApp) async {}
    public func takeKeys(through gate: InputGate) async throws -> Bool { true }
    public func comeForward() async {}
    public func bringIntoSight(_ element: ElementID, through gate: InputGate) async throws -> Bool { false }
    public func others(reachedBy command: HandCommand, at aim: Aim) async -> [FrontApp]? { nil }
    public func taskBegins(at moment: ContinuousClock.Instant, onReturn: @escaping @Sendable (Int32, ContinuousClock.Instant) -> Void) async {}
    public func taskEnds() async {}
}
