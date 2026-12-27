import CoreGraphics
import WispHandsCore

/// The parts put together around the hands. The app makes one and keeps it, and hands `tools`, `gate` and `brain(_:)` to its
/// `HandsLoop`. While nothing is held, all of it does what the hands did without it.
@MainActor
public final class LiveParts {
    /// The hands' own tools with a listing that follows what moves and a settler that also looks.
    public let tools: HandsTools
    /// The pictures between two turns.
    public let gate: SendGate
    private let feed: any LiveFeed
    private let changes: ChangeWatch
    private let listing: TrackedListing
    private var holds: Set<FeedHold> = []

    /// `pointer` is in Quartz points. `oldest`: see `SendGate`.
    public init(
        feed: any LiveFeed, tools: HandsTools, oldest: Duration = WatchTiming.present,
        clock: any WatchClock = SystemWatchClock(), pointer: @escaping @Sendable () -> CGPoint
    ) {
        let comparing = PictureDiff()
        let changes = ChangeWatch(frames: feed, comparing: comparing, clock: clock)
        let gate = SendGate(
            frames: feed, comparing: comparing, memory: .forgotten, oldest: oldest, clock: clock, pointer: pointer
        )
        let listing = TrackedListing(listing: tools.listing, sent: gate, frames: feed)
        (self.feed, self.changes, self.gate, self.listing) = (feed, changes, gate, listing)
        self.tools = HandsTools(
            listing: listing, hands: tools.hands, settling: LiveSettler(events: tools.settling, changes: changes, clock: clock),
            watcher: tools.watcher, poster: tools.poster, prepare: tools.prepare
        )
    }

    /// Claude, with every picture passing the gate on its way out. The loop has to have this one and not `brain` itself, or no
    /// picture counts as seen and a part looks like a whole screen.
    public func brain(_ brain: any HandsBrain) -> any HandsBrain { GatedBrain(brain: brain, gate: gate) }

    // MARK: - One question

    /// Turns the feed on for one question. Give the hold back with `end`, whatever comes of the question. Throws
    /// `LiveFeedError`, and then nothing is on.
    public func begin() async throws -> FeedHold {
        let hold = try await feed.hold()
        holds.insert(hold)
        await changes.begin()
        return hold
    }

    /// Every display as it is at that moment or later, the main one first. For the first turn, and for a head start as often as
    /// it likes. One that is unplugged just then is left out.
    public func look(seenAfter moment: ContinuousClock.Instant) async throws -> [LiveFrame] {
        let displays = feed.displays
        guard !displays.isEmpty else { throw LiveFeedError.off }
        let frames = try await withThrowingTaskGroup(of: (Int, LiveFrame?).self) { [feed] group in
            for (index, display) in displays.enumerated() {
                group.addTask { (index, try await Self.frame(of: display.id, seenAfter: moment, from: feed)) }
            }
            let found = try await group.reduce(into: [Int: LiveFrame]()) { $0[$1.0] = $1.1 }
            return displays.indices.compactMap { found[$0] }
        }
        guard !frames.isEmpty else { throw LiveFeedError.noSuchDisplay }
        return frames
    }

    private nonisolated static func frame(
        of display: CGDirectDisplayID, seenAfter moment: ContinuousClock.Instant, from feed: any LiveFrames
    ) async throws -> LiveFrame? {
        do { return try await feed.frame(of: display, seenAfter: moment) } catch LiveFeedError.noSuchDisplay { return nil }
    }

    /// The question is asked about these frames: the pictures for its first turn, numbered from the pointer's screen on.
    public func open(
        with frames: [LiveFrame], pointer: CGPoint, memory: PictureMemory
    ) async throws -> [HandsPicture] {
        let pictures = try await Self.pictures(of: frames, pointer: pointer)
        await gate.begin(with: frames, pointer: pointer, memory: memory)
        return pictures
    }

    /// Not on the main thread, because a JPEG takes a few milliseconds.
    private nonisolated static func pictures(of frames: [LiveFrame], pointer: CGPoint) async throws -> [HandsPicture] {
        try SendGate.pictures(of: frames, pointer: pointer)
    }

    /// The question is over, however it went. After the last one nothing is captured any more, and no picture is kept.
    public func end(_ hold: FeedHold) async {
        guard holds.remove(hold) != nil else { return }
        await feed.release(hold)
        // A new question may have begun meanwhile, and what is remembered is its own by then.
        guard holds.isEmpty else { return }
        await gate.forget()
        await listing.forget()
    }
}

private struct GatedBrain: HandsBrain {
    let brain: any HandsBrain
    let gate: SendGate

    func reply(to turn: HandsTurn) async throws -> AsyncThrowingStream<String, Error> {
        let pictures = await gate.send(turn.look.pictures)
        return try await brain.reply(to: HandsTurn(
            number: turn.number, request: turn.request,
            look: ScreenLook(pictures: pictures, screens: turn.look.screens, list: turn.look.list),
            results: turn.results, earlier: turn.earlier
        ))
    }
}
