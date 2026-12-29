import CoreGraphics

/// Watches what changes on every display while the feed is on, and answers questions about it. It reacts to pictures and
/// never looks at regular intervals. Every wait has an end.
public actor ChangeWatch: ChangeWatching {
    /// How one display looked last, and what has happened on it.
    private struct Seen {
        /// Of the last frame with a change, not of the last frame: a slow fade never differs enough from one to the next.
        let gray: GrayImage
        let serial: Int
        let capturedAt: ContinuousClock.Instant
        let log: ChangeLog
    }

    /// An area of one display, or everything.
    private struct Place {
        let display: CGDirectDisplayID?
        let area: PixelRect?

        static let anywhere = Place(display: nil, area: nil)
    }

    /// More than any picture has. For a display that nobody knows the size of.
    private static let anySize = PixelRect(x: 0, y: 0, width: 1 << 20, height: 1 << 20)

    private let frames: any LiveFrames
    private let comparing: any PictureComparing
    private let clock: any WatchClock
    private var hasBegun = false
    private var seen: [CGDirectDisplayID: Seen] = [:]
    private var readers: [CGDirectDisplayID: Task<Void, Never>] = [:]
    /// The waits under way. News ends them, and then the question is looked at again.
    private var waits: [Int: Task<Void, Error>] = [:]
    private var lastWait = 0

    public init(frames: any LiveFrames, comparing: any PictureComparing, clock: any WatchClock = SystemWatchClock()) {
        self.frames = frames
        self.comparing = comparing
        self.clock = clock
    }

    deinit {
        readers.values.forEach { $0.cancel() }
    }

    /// Call it after `hold`. It has the first pictures once it returns, and ends with the feed. A second call does no harm.
    public func begin() {
        hasBegun = true
        catchUp()
    }

    // MARK: - Questions

    public func change(on display: CGDirectDisplayID, since moment: ContinuousClock.Instant) async -> ScreenChange? {
        catchUp()
        let now = clock.now
        if let log = seen[display]?.log { return log.change(on: display, since: moment, now: now) }
        let size = frames.displays.first { $0.id == display }?.bounds ?? Self.anySize
        return ScreenChange(display: display, areas: [size], firstAt: moment, lastAt: now)
    }

    public func quiet(
        for duration: Duration, since moment: ContinuousClock.Instant, until end: ContinuousClock.Instant
    ) async throws -> Bool {
        try await quiet(in: .anywhere, for: duration, since: moment, until: end)
    }

    /// The same for one area of one display. What goes on around it does not matter.
    public func quiet(
        in area: PixelRect, of display: CGDirectDisplayID, for duration: Duration, since moment: ContinuousClock.Instant,
        until end: ContinuousClock.Instant
    ) async throws -> Bool {
        try await quiet(in: Place(display: display, area: area), for: duration, since: moment, until: end)
    }

    public func appearance(
        since moment: ContinuousClock.Instant, until end: ContinuousClock.Instant
    ) async throws -> ScreenChange? {
        try await appearance(in: .anywhere, since: moment, until: end)
    }

    /// The same for one area of one display: whether something appeared where it was expected.
    public func appearance(
        in area: PixelRect, of display: CGDirectDisplayID, since moment: ContinuousClock.Instant,
        until end: ContinuousClock.Instant
    ) async throws -> ScreenChange? {
        try await appearance(in: Place(display: display, area: area), since: moment, until: end)
    }

    public func arrival(
        since step: ContinuousClock.Instant, newerThan seen: ContinuousClock.Instant, until end: ContinuousClock.Instant
    ) async throws -> Bool {
        while true {
            try Task.checkCancellation()
            catchUp()
            let (now, last) = (clock.now, self.seen.values.compactMap { $0.log.lastMotion(after: step) }.max())
            let restsAt = last.map { $0 + WatchTiming.rest }
            if let last, let restsAt, last > seen, now >= restsAt, hasArrived(since: step, newerThan: seen) { return true }
            guard !self.seen.isEmpty, now < end else { return false }
            try await waitForNews(until: restsAt.map { $0 > now ? min($0, end) : end } ?? end)
        }
    }

    public func lastChange(since moment: ContinuousClock.Instant) async -> ContinuousClock.Instant? {
        catchUp()
        return logs(of: .anywhere).compactMap { $0.log.last(after: moment) }.max()
    }

    /// Where a cursor blinks on that display. It says nothing about what is on the screen.
    public func cursors(on display: CGDirectDisplayID) -> [PixelRect] {
        catchUp()
        return seen[display]?.log.cursors(at: clock.now) ?? []
    }

    // MARK: - Answers

    private func quiet(
        in place: Place, for duration: Duration, since moment: ContinuousClock.Instant, until end: ContinuousClock.Instant
    ) async throws -> Bool {
        while true {
            try Task.checkCancellation()
            catchUp()
            let logs = logs(of: place)
            guard !logs.isEmpty else { return true }
            let last = logs.compactMap { $0.log.last(after: moment, in: place.area) }.max()
            // Something may be moving although no picture since then has shown it yet.
            let quietAt = last.map { $0 + duration } ?? min(moment + WatchTiming.still, end)
            let now = clock.now
            if now >= quietAt { return true }
            guard now < end else { return false }
            try await waitForNews(until: min(quietAt, end))
        }
    }

    private func appearance(
        in place: Place, since moment: ContinuousClock.Instant, until end: ContinuousClock.Instant
    ) async throws -> ScreenChange? {
        while true {
            try Task.checkCancellation()
            catchUp()
            let logs = logs(of: place)
            let changes = logs.compactMap { id, log in
                log.first(after: moment, until: end, in: place.area)
                    .flatMap { ScreenChange(display: id, areas: $0.areas, firstAt: $0.at, lastAt: $0.at) }
            }
            if let first = changes.min(by: { $0.firstAt < $1.firstAt }) { return first }
            guard !logs.isEmpty, clock.now < end else { return nil }
            try await waitForNews(until: end)
        }
    }

    /// Whether more than a few controls that light up is newer than `moment`, and each display with that on it shows more than blank paper wherever the step has
    /// changed something.
    private func hasArrived(since step: ContinuousClock.Instant, newerThan moment: ContinuousClock.Instant) -> Bool {
        let news = seen.values.filter { $0.log.areas(after: moment).isReaction }
        return !news.isEmpty && news.allSatisfy { !PageFill.isBlank($0.gray, in: $0.log.areas(after: step)) }
    }

    private func logs(of place: Place) -> [(id: CGDirectDisplayID, log: ChangeLog)] {
        seen.filter { place.display == nil || place.display == $0.key }.map { ($0.key, $0.value.log) }
    }

    /// Returns at that moment, or earlier when there may be a new answer.
    private func waitForNews(until end: ContinuousClock.Instant) async throws {
        let wait = Task { [clock] in try await clock.sleep(until: end) }
        lastWait += 1
        let number = lastWait
        waits[number] = wait
        defer { waits[number] = nil }
        do {
            try await withTaskCancellationHandler { try await wait.value } onCancel: { wait.cancel() }
        } catch is CancellationError {
            // Either there is news, or whoever asked was cancelled. The question is looked at again and finds out.
        }
    }

    private func tellNews() {
        waits.values.forEach { $0.cancel() }
    }

    // MARK: - Pictures

    /// Takes in what the feed has by now, so that no answer is older than its newest pictures.
    private func catchUp() {
        guard hasBegun else { return }
        follow()
        frames.displays.compactMap { frames.newest(of: $0.id) }.forEach(take)
    }

    /// Forgets displays that are gone and reads those that have joined.
    private func follow() {
        let displays = frames.displays.map(\.id)
        seen = seen.filter { displays.contains($0.key) }
        displays.filter { readers[$0] == nil }.forEach(read)
    }

    private func read(_ display: CGDirectDisplayID) {
        let arrivals = frames.arrivals(of: display)
        readers[display] = Task { [weak self] in
            for await frame in arrivals { await self?.arrived(frame) }
            await self?.ended(display)
        }
    }

    private func arrived(_ frame: LiveFrame) {
        take(frame)
        follow()
    }

    private func ended(_ display: CGDirectDisplayID) {
        readers[display] = nil
        seen[display] = nil
        tellNews()
    }

    private func take(_ frame: LiveFrame) {
        let id = frame.display.id
        guard let last = seen[id] else {
            let log = ChangeLog(of: frame.gray.bounds, since: frame.capturedAt)
            seen[id] = Seen(gray: frame.gray, serial: frame.serial, capturedAt: frame.capturedAt, log: log)
            return
        }
        guard frame.serial != last.serial, frame.capturedAt >= last.capturedAt else { return }
        let areas = comparing.areas(from: last.gray, to: frame.gray)
        let isSameSize = frame.gray.bounds == last.log.bounds
        seen[id] = Seen(
            gray: areas.isEmpty ? last.gray : frame.gray, serial: frame.serial, capturedAt: frame.capturedAt,
            log: isSameSize
                ? last.log.adding(areas, at: frame.capturedAt)
                : last.log.restarted(as: frame.gray.bounds, at: frame.capturedAt)
        )
        if !areas.isEmpty { tellNews() }
    }
}
