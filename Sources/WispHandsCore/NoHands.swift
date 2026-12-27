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
    func aim(_ command: HandCommand, on screens: [ScreenFrame]) throws -> Aim { throw reason }
    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) throws -> HandsEffect { throw reason }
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
