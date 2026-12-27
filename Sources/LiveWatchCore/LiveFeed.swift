import CoreGraphics

/// The newest picture of every display. Reading never waits for the capture, never changes anything and is safe from any
/// thread and for any number of readers, so a head start may read along with a task.
public protocol LiveFrames: Sendable {
    /// The displays being watched, the main one first. Empty while the feed is off.
    var displays: [LiveDisplay] { get }

    /// The newest frame there is, however old. Nil before the first one, and for a display that is not watched.
    func newest(of display: CGDirectDisplayID) -> LiveFrame?

    /// A frame that is known to be true at that moment or later: `seenAt >= moment`. Returns at once when there is one. Waits
    /// for the stream for `WatchTiming.frameWait`, then takes a single picture: a stream can fall silent on a quiet screen.
    /// Throws `LiveFeedError` or `CancellationError`.
    func frame(of display: CGDirectDisplayID, seenAfter moment: ContinuousClock.Instant) async throws -> LiveFrame

    /// The newest frame, if there is one, and then every new picture. A slow reader misses pictures but always gets the
    /// newest. A picture that only stays true (`seenAt`) is not sent again. Ends when the feed goes off.
    func arrivals(of display: CGDirectDisplayID) -> AsyncStream<LiveFrame>
}

/// Turns the pictures on and off. Only the app does that, never one of the parts.
public protocol LiveFeed: LiveFrames {
    /// Returns once every display has a frame, or after `WatchTiming.start` with those that have one. The feed is on as long
    /// as there is at least one hold, so an old question that ends late cannot switch off a new one. Throws `LiveFeedError`;
    /// there is no hold then.
    func hold() async throws -> FeedHold
    /// Every display that is captured, the main one first, also one that has not shown a picture yet: `displays` leaves that
    /// out. Throws the reason when nothing is captured, such as `.endedByUser`.
    func allDisplays() throws -> [LiveDisplay]
    /// More than once does no harm. After the last one nothing is captured, and no frame is kept.
    func release(_ hold: FeedHold) async
}

public struct FeedHold: Hashable, Sendable {
    public let number: Int

    public init(number: Int) {
        self.number = number
    }
}

public enum LiveFeedError: Error, Equatable, Sendable {
    /// No Screen Recording permission. The feed never asks for it.
    case notAllowed
    /// The user ended it in the menu bar. It does not start again by itself, and takes no single pictures either.
    case endedByUser
    /// Unplugged, or never there.
    case noSuchDisplay
    /// Nobody holds it.
    case off
    /// macOS refused. The string is its reason, without anything from the screen.
    case failed(String)
}
