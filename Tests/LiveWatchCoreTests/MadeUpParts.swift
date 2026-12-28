import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import WispHandsFakes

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

extension LiveParts {
    /// An answer whose first turn has gone out with the camera's pictures of these screens, number 1 first. Nothing is watched yet.
    @discardableResult
    func asked(
        _ claude: NotingBrain = NotingBrain(), about shown: [(display: LiveDisplay, gray: GrayImage)], memory: PictureMemory = .forgotten,
        list: ElementList = ElementList(app: nil, elements: [])
    ) async throws -> Int {
        let answer = begin(memory: memory)
        let pictures = shown.enumerated().map { HandsPicture.fromCamera($1.gray, of: $1.display.numbered($0 + 1)) }
        await tools.listing.adopt(list)
        let look = ScreenLook(pictures: pictures, screens: pictures.map(\.screen), list: list)
        _ = try await brain(claude).reply(to: HandsTurn(number: 1, request: "Do it", look: look))
        return answer
    }

    /// The same, and it has begun to act: the live view is on.
    func acting(
        _ claude: NotingBrain = NotingBrain(), on shown: [(display: LiveDisplay, gray: GrayImage)], memory: PictureMemory = .forgotten,
        list: ElementList = ElementList(app: nil, elements: [])
    ) async throws -> LiveTask {
        try await asked(claude, about: shown, memory: memory, list: list)
        let task = watch()
        try await task.open(on: shown.enumerated().map { $1.display.numbered($0 + 1) })
        return task
    }
}
