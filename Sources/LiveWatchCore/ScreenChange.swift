import CoreGraphics

/// What is new on a display.
public struct ScreenChange: Equatable, Sendable {
    public let display: CGDirectDisplayID
    /// In pixels of the display's picture. At least one, and at most `WatchLimits.areas`.
    public let areas: [PixelRect]
    /// When the first and the last of the frames that brought it were captured.
    public let firstAt: ContinuousClock.Instant
    public let lastAt: ContinuousClock.Instant

    /// Nil without areas: that is no change.
    public init?(
        display: CGDirectDisplayID, areas: [PixelRect], firstAt: ContinuousClock.Instant, lastAt: ContinuousClock.Instant
    ) {
        guard !areas.isEmpty else { return nil }
        self.display = display
        self.areas = areas
        self.firstAt = firstAt
        self.lastAt = max(firstAt, lastAt)
    }

    /// The smallest rectangle around all of it.
    public var box: PixelRect {
        areas.dropFirst().reduce(areas[0]) { $0.union($1) }
    }

    public func touches(_ area: PixelRect) -> Bool {
        areas.contains { $0.intersection(area) != nil }
    }
}

/// Compares two pictures of the same display. Plain logic without a memory.
public protocol PictureComparing: Sendable {
    /// Where they differ, the largest area first, at most `WatchLimits.areas`. One typed letter counts. The faint noise of
    /// scaling does not. Empty when they look alike, and everything when their sizes differ.
    func areas(from old: GrayImage, to new: GrayImage) -> [PixelRect]
}

/// Knows what happened on the displays. Nothing here counts what moves by itself, such as a video, a spinner or a clock: an
/// area that changed in each of the `WatchTiming.restlessStretches` seconds before `moment`.
///
/// While it is not watching, it holds nobody up and calls nothing unchanged.
public protocol ChangeWatching: Sendable {
    /// Everything that changed on that display after `moment`, also what has changed back since. Nil when nothing did. All
    /// of the picture if it was not watching at that moment, or no longer remembers.
    func change(on display: CGDirectDisplayID, since moment: ContinuousClock.Instant) async -> ScreenChange?

    /// Whether it is quiet: no display has changed for `duration`. Returns true at once if the last change is that long ago, or
    /// it is not watching. If nothing has changed since `moment`, that only counts once two pictures could have shown it, so
    /// from `WatchTiming.still` after `moment` on, or from `end`. Otherwise it waits for that, and returns false at `end`.
    /// Throws `CancellationError`.
    func quiet(
        for duration: Duration, since moment: ContinuousClock.Instant, until end: ContinuousClock.Instant
    ) async throws -> Bool

    /// Whether something appeared: the first change after `moment` on any display. Returns as soon as there is one, at once
    /// if it is there already, and nil at `end`, or at once when it is not watching. Throws `CancellationError`.
    func appearance(since moment: ContinuousClock.Instant, until end: ContinuousClock.Instant) async throws -> ScreenChange?

    /// When any display last changed after `moment`. Nil when none did, and when it is not watching.
    func lastChange(since moment: ContinuousClock.Instant) async -> ContinuousClock.Instant?
}
