import LiveWatchCore
import LiveWatchFakes
import WispHandsCore

/// The parts around hands that do nothing, for what is not about a whole task.
@MainActor
enum MadeUpParts {
    static func around(
        _ feed: any LiveFeed, listing: any ElementListing, hands: any HandsActing = NoHands(), log: CallLog, clock: VirtualClock
    ) -> LiveParts {
        let tools = HandsTools(
            listing: listing, hands: hands, settling: FakeEventSettling(log: log, clock: clock), watcher: NoWatcher(),
            poster: NoPoster()
        )
        return LiveParts(feed: feed, tools: tools, clock: clock) { .zero }
    }
}

/// Claude, who says nothing.
actor NotingBrain: HandsBrain {
    private(set) var turns: [HandsTurn] = []

    func reply(to turn: HandsTurn) async throws -> AsyncThrowingStream<String, Error> {
        turns.append(turn)
        return AsyncThrowingStream { $0.finish() }
    }
}

struct NoHands: HandsActing {
    var onPerform: @Sendable () -> Void = {}

    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        onPerform()
        return .done
    }
}

struct NoPoster: EventPosting {
    func post(_ event: InputEvent) throws {}
}

@MainActor
private final class NoWatcher: StopWatching {
    func start(_ onStop: @escaping @MainActor (StopReason) -> Void) {}
    func stop() {}
}
