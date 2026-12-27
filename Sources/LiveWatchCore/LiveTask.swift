import CoreGraphics
import WispHandsCore

/// The watching that one task needs, from its first step until it is over. The feed is on as long as any of these has not ended.
@MainActor
public final class LiveTask {
    /// The number of the answer that acts.
    let answer: Int
    private let parts: LiveParts
    private let start: Task<FeedHold, Error>
    private var isOver = false

    init(parts: LiveParts, answer: Int) {
        (self.parts, self.answer) = (parts, answer)
        start = Task {
            let hold = try await parts.feed.hold()
            await parts.changes.begin()
            return hold
        }
    }

    /// Returns once there is a frame of every screen that the hands know, and from then on they go by the live view. Until then they work
    /// as they do without one. Throws when there is none, or when the displays are not the hands' any more: then nothing has changed for
    /// them, and `end` has to be called all the same.
    /// - Parameter screens: As the hands know them, by the numbers that Claude uses.
    public func open(on screens: [ScreenFrame]) async throws {
        try await waitForStart()
        let displays = try await displays(showing: screens.sorted { $0.number < $1.number })
        guard !isOver else { throw CancellationError() }
        try await parts.gate.open(on: displays, for: answer)
        await parts.listing.saw(await Self.looks(like: await parts.gate.wholes(), in: parts.feed))
    }

    /// How the screens look now, and where they no longer look as in the pictures that Claude has.
    private nonisolated static func looks(like pictures: [SentPicture], in frames: any LiveFrames) async -> [ScreenGlance] {
        pictures.compactMap { picture in frames.newest(of: picture.display).flatMap { ScreenGlance(given: picture, now: $0) } }
    }

    /// The task is over, however it went. Returns once its share of the feed is given back.
    public func end() async {
        guard !isOver else { return }
        isOver = true
        start.cancel()
        async let isForgotten: Void = parts.stopKnowing(answer)
        if case let .success(hold) = await start.result { await parts.feed.release(hold) }
        await isForgotten
    }

    /// Returns once the feed is on. Who is cancelled need not wait for that.
    private func waitForStart() async throws {
        let start = start
        try await withTaskCancellationHandler { _ = try await start.value } onCancel: { start.cancel() }
        try Task.checkCancellation()
    }

    /// The display of each screen, once it has a frame that is true now. One that is late gets a single picture instead.
    private func displays(showing screens: [ScreenFrame]) async throws -> [CGDirectDisplayID] {
        let all = try parts.feed.allDisplays()
        let displays = screens.compactMap { screen in all.first { $0.shows(screen) } }
        // Claude's numbers have to go on meaning the same screens.
        guard !displays.isEmpty, displays.count == screens.count, screens.map(\.number) == Array(1...displays.count) else {
            throw LiveFeedError.noSuchDisplay
        }
        let (feed, moment) = (parts.feed, parts.clock.now - WatchTiming.present)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for display in displays { group.addTask { _ = try await feed.frame(of: display.id, seenAfter: moment) } }
            try await group.waitForAll()
        }
        return displays.map(\.id)
    }
}

private extension LiveDisplay {
    /// Whether a pixel of a picture of that screen is the same pixel here. The app counts from another corner, so the place may have
    /// come back a hair different.
    func shows(_ screen: ScreenFrame) -> Bool {
        let hair = 0.01
        return pixelWidth == screen.pixelWidth && pixelHeight == screen.pixelHeight
            && abs(frame.minX - screen.frame.minX) < hair && abs(frame.minY - screen.frame.minY) < hair
            && abs(frame.width - screen.frame.width) < hair && abs(frame.height - screen.frame.height) < hair
    }
}
