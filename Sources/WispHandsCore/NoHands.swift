extension HandsTools {
    /// A Mac that Wisp cannot use, for whatever `reason`. Questions are answered as ever, and a task ends with that reason before it did
    /// anything. Tests get these as well, so that none of them ever reaches the real mouse and keyboard by mistake.
    @MainActor
    public static func refusing(_ reason: any Error) -> HandsTools {
        let none = NoHands(reason: reason)
        return HandsTools(listing: none, hands: none, settling: none, watcher: NoWatch(reason: reason), poster: none)
    }
}

private struct NoHands: ElementListing, HandsActing, ScreenSettling, EventPosting {
    let reason: any Error

    /// For the list of controls and for the settler alike.
    func begin() {}
    func read() -> ElementList { .nothing }
    func preview(isNew: Bool) -> ElementList { .nothing }
    func adopt(_ list: ElementList) {}
    func number(of name: String, for command: HandCommand) throws -> ElementID { throw reason }
    func aim(_ command: HandCommand, on screens: [ScreenFrame]) throws -> Aim { throw reason }
    func inFront() -> FrontApp? { nil }
    func workplace() -> FrontApp? { nil }
    func work(in app: FrontApp?) {}
    func sight() -> Sight { .inFront }
    func lastSight() -> Sight { .inFront }
    func isUsed() -> Bool { false }
    func canBeSeen() -> Bool { true }
    func hasVisited(since moment: ContinuousClock.Instant) -> Bool { false }
    func hasTyped(since moment: ContinuousClock.Instant) -> Bool { false }
    func namedWindow() -> Int? { nil }
    func staysInTab() -> Bool { false }
    func judges(_ asksBeforeRisky: Bool) {}
    func taskBegins() {}
    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) throws -> HandsEffect { throw reason }
    func perform(_ command: HandCommand, aim: Aim, mayTakeFront: Bool, through gate: InputGate) throws -> HandsEffect { throw reason }
    func giveFront(to app: FrontApp) {}
    func takeKeys(through gate: InputGate) throws -> Bool { throw reason }
    func comeForward() {}
    func bringIntoSight(_ element: ElementID, through gate: InputGate) throws -> Bool { throw reason }
    func others(reachedBy command: HandCommand, at aim: Aim) -> [FrontApp]? { nil }
    func taskBegins(at moment: ContinuousClock.Instant, onReturn: @escaping @Sendable (Int32, ContinuousClock.Instant) -> Void) {}
    func taskEnds() {}
    func settle(_ moment: SettleMoment) {}
    func end() {}
    func post(_ event: InputEvent) throws { throw reason }
}

@MainActor
private final class NoWatch: StopWatching {
    let reason: any Error

    init(reason: any Error) { self.reason = reason }

    func start(_ onStop: @escaping @MainActor (StopReason) -> Void) throws { throw reason }
    func stop() {}
}
