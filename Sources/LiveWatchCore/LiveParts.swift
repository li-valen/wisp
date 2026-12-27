import CoreGraphics
import WispHandsCore

/// The parts put together around the hands. The app makes one and keeps it, and gives `tools`, `gate` and `brain(_:)` to its
/// `HandsLoop`. While no question is open, the tools do what the hands' own did.
@MainActor
public final class LiveParts {
    /// The hands' own tools with a listing that follows what moves and a settler that also looks.
    public let tools: HandsTools
    /// The pictures between two turns.
    public let gate: SendGate
    /// The parts that Claude can name in the reply that is being written. See `SendGate.origins`.
    public private(set) var origins: [Int: PartOrigin] = [:]
    fileprivate let feed: any LiveFeed
    fileprivate let changes: ChangeWatch
    private let listing: TrackedListing
    private var questions = 0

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
        let settler = LiveSettler(events: tools.settling, changes: changes, clock: clock)
        (self.feed, self.changes, self.gate, self.listing) = (feed, changes, gate, listing)
        self.tools = HandsTools(
            listing: listing, hands: NotedHands(hands: tools.hands, settler: settler), settling: settler, watcher: tools.watcher,
            poster: tools.poster, prepare: tools.prepare
        )
    }

    /// Claude, with every picture passing the gate on its way out. The loop has to have this one and not `brain` itself, or no
    /// picture counts as seen and a part looks like a whole screen.
    public func brain(_ brain: any HandsBrain) -> any HandsBrain {
        GatedBrain(brain: brain, gate: gate) { [weak self] in self?.origins = $0 }
    }

    /// Turns the feed on for a question. Call it as soon as it is clear that there is one: the first picture takes a moment, and
    /// what moves by itself is only known after three seconds.
    public func question() -> LiveQuestion {
        questions += 1
        return LiveQuestion(parts: self)
    }

    /// Claude's pictures come from elsewhere, from now on or for the question that begins. Whoever takes them has to call this
    /// first: a pixel of theirs would be looked up in an old picture, and land on what that one showed there.
    public func standDown() async {
        origins = [:]
        await gate.forget()
    }

    fileprivate func open(with look: FirstLook, memory: PictureMemory) async {
        origins = [:]
        await gate.begin(with: look, memory: memory)
    }

    /// After the last question no picture is kept. If another one has begun meanwhile, what is remembered may be its own.
    fileprivate func questionEnded() async {
        questions -= 1
        guard questions == 0 else { return }
        // Side by side, so that both are over before anything that a new question does.
        async let pictures: Void = gate.forget()
        async let lists: Void = listing.forget()
        _ = await (pictures, lists)
    }
}

/// The watching that one question needs, until its answer is over. The feed is on as long as any question has not ended.
@MainActor
public final class LiveQuestion {
    private let parts: LiveParts
    private let start: Task<FeedHold, Error>
    private var isOver = false

    fileprivate init(parts: LiveParts) {
        self.parts = parts
        start = Task {
            let hold = try await parts.feed.hold()
            await parts.changes.begin()
            return hold
        }
    }

    /// Every screen as it is at that moment or later, once the feed is on. For the first turn, and for a head start as often as
    /// it likes. A display that is unplugged just then is left out, but never one that is only slow. Throws `LiveFeedError`, also
    /// when the feed would not go on: then take the pictures in another way, unless it is `.endedByUser`.
    public func look(seenAfter moment: ContinuousClock.Instant, pointer: CGPoint) async throws -> FirstLook {
        try await waitForStart()
        return try await Self.look(at: parts.feed, seenAfter: moment, pointer: pointer)
    }

    /// Returns once the feed is on. Who is cancelled need not wait for that. The start goes on, as others may be waiting for it,
    /// until `end`.
    private func waitForStart() async throws {
        let start = start
        let (news, continuation) = AsyncStream.makeStream(of: Void.self)
        Task {
            _ = await start.result
            continuation.finish()
        }
        for await _ in news {}
        try Task.checkCancellation()
        _ = try await start.value
    }

    /// The question is asked about this look, over a connection with that memory. From here on the parts work for it.
    public func open(with look: FirstLook, memory: PictureMemory) async {
        guard !isOver else { return }
        await parts.open(with: look, memory: memory)
    }

    /// The question is over, however it went. Returns once its share of the feed is given back.
    public func end() async {
        guard !isOver else { return }
        isOver = true
        start.cancel()
        if case let .success(hold) = await start.result { await parts.feed.release(hold) }
        await parts.questionEnded()
    }

    private nonisolated static func look(
        at feed: any LiveFeed, seenAfter moment: ContinuousClock.Instant, pointer: CGPoint
    ) async throws -> FirstLook {
        let displays = try feed.allDisplays()
        guard !displays.isEmpty else { throw LiveFeedError.off }
        let frames = try await withThrowingTaskGroup(of: (Int, LiveFrame?).self) { group in
            for (index, display) in displays.enumerated() {
                group.addTask { (index, try await frame(of: display.id, seenAfter: moment, from: feed)) }
            }
            let found = try await group.reduce(into: [Int: LiveFrame]()) { $0[$1.0] = $1.1 }
            return displays.indices.compactMap { found[$0] }
        }
        return try FirstLook(frames, pointer: pointer)
    }

    private nonisolated static func frame(
        of display: CGDirectDisplayID, seenAfter moment: ContinuousClock.Instant, from feed: any LiveFrames
    ) async throws -> LiveFrame? {
        do { return try await feed.frame(of: display, seenAfter: moment) } catch LiveFeedError.noSuchDisplay { return nil }
    }
}

/// Tells the settler when a step begins.
private struct NotedHands: HandsActing {
    let hands: any HandsActing
    let settler: LiveSettler

    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        await settler.stepBegins()
        return try await hands.perform(command, aim: aim, through: gate)
    }
}

private struct GatedBrain: HandsBrain {
    let brain: any HandsBrain
    let gate: SendGate
    let onParts: @MainActor @Sendable ([Int: PartOrigin]) -> Void

    func reply(to turn: HandsTurn) async throws -> AsyncThrowingStream<String, Error> {
        let pictures = await gate.send(turn.look.pictures)
        await onParts(gate.origins)
        return try await brain.reply(to: HandsTurn(
            number: turn.number, request: turn.request,
            look: ScreenLook(pictures: pictures, screens: await gate.known(turn.look.screens), list: turn.look.list),
            results: turn.results, earlier: turn.earlier
        ))
    }
}
