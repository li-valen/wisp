import CoreGraphics
import WispHandsCore

/// The parts put together around the hands. The app makes one and keeps it, and gives `tools`, `brain(_:)` and a `LiveEyes` to its
/// `HandsLoop`. As long as no `LiveTask` is open, the tools do what the hands' own did.
@MainActor
public final class LiveParts {
    /// The hands' own tools with a listing that follows what moves and a settler that also looks.
    public let tools: HandsTools
    /// The pictures between two turns, and what Claude has of all of them.
    public let gate: SendGate
    /// The parts that Claude can name in the reply that is being written. See `SendGate.origins`.
    public private(set) var origins: [Int: PartOrigin] = [:]
    let feed: any LiveFeed
    let changes: ChangeWatch
    let listing: TrackedListing
    let clock: any WatchClock
    /// The newest answer, and what its connection remembers.
    private var answer = SendGate.NewAnswer(number: 0, memory: .forgotten)

    /// `pointer` is in Quartz points. `oldest`: see `SendGate`.
    public init(
        feed: any LiveFeed, tools: HandsTools, oldest: Duration = WatchTiming.present,
        clock: any WatchClock = SystemWatchClock(), pointer: @escaping @Sendable () -> CGPoint
    ) {
        let comparing = PictureDiff()
        let changes = ChangeWatch(frames: feed, comparing: comparing, clock: clock)
        let gate = SendGate(
            frames: feed, comparing: comparing, memory: .forgotten, oldest: oldest, clock: clock,
            cursors: { await changes.cursors(on: $0) }, pointer: pointer
        )
        let listing = TrackedListing(listing: tools.listing, sent: gate, frames: feed, clock: clock)
        let settler = LiveSettler(events: tools.settling, changes: changes, clock: clock) { [listing = tools.listing] in await listing.lastSight() == .inFront }
        (self.feed, self.changes, self.gate, self.listing, self.clock) = (feed, changes, gate, listing, clock)
        self.tools = tools.with(listing: listing, hands: NotedHands(hands: tools.hands, settler: settler), settling: settler)
    }

    /// Claude, with every picture passing the gate on its way out. The loop has to have this one and not `brain` itself, or nobody
    /// knows which pictures Claude has.
    public func brain(_ brain: any HandsBrain) -> any HandsBrain {
        GatedBrain(brain: brain, parts: self)
    }

    // MARK: - Answers

    /// An answer begins, over a connection with that memory. Nothing is watched for it yet, and most answers never need that. Returns its
    /// number, for `end`.
    public func begin(memory: PictureMemory) -> Int {
        answer = SendGate.NewAnswer(number: answer.number + 1, memory: memory)
        return answer.number
    }

    /// The answer is over, however it went. No picture and no list is kept, unless they belong to the next one already.
    public func end(_ number: Int) async {
        await stopKnowing(number)
        if number == answer.number { await listing.forget() }
    }

    /// Turns the feed on, for the answer that has just begun to act.
    public func watch() -> LiveTask { LiveTask(parts: self, answer: answer.number) }

    /// The hands go by no picture of that answer any more.
    func stopKnowing(_ number: Int) async {
        if number == answer.number { origins = [:] }
        await gate.forget(number)
    }

    fileprivate func passing(_ turn: HandsTurn) async -> HandsTurn {
        guard let sent = await gate.sending(turn.look, beginning: turn.number == 1 ? answer : nil) else { return turn }
        origins = sent.origins
        return HandsTurn(number: turn.number, request: turn.request, look: sent.look, results: turn.results, earlier: turn.earlier)
    }
}

/// Tells the settler when a step begins.
private struct NotedHands: HandsActing {
    let hands: any HandsActing
    let settler: LiveSettler

    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        try await perform(command, aim: aim, mayTakeFront: true, through: gate)
    }

    func perform(_ command: HandCommand, aim: Aim, mayTakeFront: Bool, through gate: InputGate) async throws -> HandsEffect {
        await settler.stepBegins()
        return try await hands.perform(command, aim: aim, mayTakeFront: mayTakeFront, through: gate)
    }

    func giveFront(to app: FrontApp) async { await hands.giveFront(to: app) }
    func takeKeys(through gate: InputGate) async throws -> Bool { try await hands.takeKeys(through: gate) }
    func comeForward() async { await hands.comeForward() }
    func bringIntoSight(_ element: ElementID, through gate: InputGate) async throws -> Bool { try await hands.bringIntoSight(element, through: gate) }
    func others(reachedBy command: HandCommand, at aim: Aim) async -> [FrontApp]? { await hands.others(reachedBy: command, at: aim) }
    func taskBegins(at moment: ContinuousClock.Instant, onReturn: @escaping @Sendable (Int32, ContinuousClock.Instant) -> Void) async {
        await hands.taskBegins(at: moment, onReturn: onReturn)
    }
    func taskEnds() async { await hands.taskEnds() }
}

private struct GatedBrain: HandsBrain {
    let brain: any HandsBrain
    let parts: LiveParts

    func reply(to turn: HandsTurn) async throws -> AsyncThrowingStream<String, Error> {
        try await brain.reply(to: await parts.passing(turn))
    }
}
