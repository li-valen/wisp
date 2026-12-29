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

    /// Whether what was waited for has come and stands still. True once more than a few controls have changed after `seen`, there is something to see
    /// wherever `step` has changed something, and no picture shows a change since `WatchTiming.rest`, not counting a cursor that blinks. `seen` is when Claude
    /// looked last, and not before `step`. Otherwise false at `end`, or at once when it is not watching. Throws `CancellationError`.
    func arrival(since step: ContinuousClock.Instant, newerThan seen: ContinuousClock.Instant, until end: ContinuousClock.Instant) async throws -> Bool

    /// When any display last changed after `moment`. Nil when none did, and when it is not watching.
    func lastChange(since moment: ContinuousClock.Instant) async -> ContinuousClock.Instant?
}

extension ChangeWatching {
    /// For who cannot tell.
    public func arrival(
        since step: ContinuousClock.Instant, newerThan seen: ContinuousClock.Instant, until end: ContinuousClock.Instant
    ) async throws -> Bool { false }
}

/// The control under the mouse, the one it has left, the one with the focus and a cursor.
private let mostHighlights = 4

extension [PixelRect] {
    /// Whether it is more than a few controls that light up or fade.
    var isReaction: Bool {
        count > mostHighlights || contains { $0.width > WatchLimits.control.width || $0.height > WatchLimits.control.height }
    }
}
