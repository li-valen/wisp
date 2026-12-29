import CoreGraphics
import WispHandsCore

/// What changed on one display and when, over the last seconds. Knows which of it moves by itself.
struct ChangeLog: Equatable, Sendable {
    /// The changes of one frame.
    struct Entry: Equatable, Sendable {
        let areas: [PixelRect]
        /// When the frame was captured.
        let at: ContinuousClock.Instant
    }

    /// Longer than `WatchTiming.memory`: what moves by itself shows in the seconds before the moment that is asked about, and
    /// that must not be forgotten while someone waits for the answer.
    private static let kept = WatchTiming.memory + HandsTiming.settle(.after(.wait())).limit + RestlessPlaces.needed

    /// The whole picture.
    let bounds: PixelRect
    /// Since when nothing was missed.
    let since: ContinuousClock.Instant
    /// The oldest first.
    private let entries: [Entry]

    init(of bounds: PixelRect, since: ContinuousClock.Instant) {
        self.init(bounds: bounds, since: since, entries: [])
    }

    private init(bounds: PixelRect, since: ContinuousClock.Instant, entries: [Entry]) {
        self.bounds = bounds
        self.since = since
        self.entries = entries
    }

    var count: Int { entries.count }

    /// Frames have to come in the order in which they were captured.
    func adding(_ areas: [PixelRect], at moment: ContinuousClock.Instant) -> ChangeLog {
        guard !areas.isEmpty else { return self }
        let recent = entries.drop { $0.at < moment - Self.kept }
        return ChangeLog(bounds: bounds, since: since, entries: recent + [Entry(areas: areas, at: moment)])
    }

    /// The pictures have another size from now on, so the places noted so far mean nothing any more.
    func restarted(as bounds: PixelRect, at moment: ContinuousClock.Instant) -> ChangeLog {
        ChangeLog(bounds: bounds, since: since, entries: [Entry(areas: [bounds], at: moment)])
    }

    // MARK: - Answers. What moves by itself is in none of them.

    /// Everything after `moment`. All of the picture if that was before the log began or is longer ago than it remembers.
    func change(on display: CGDirectDisplayID, since moment: ContinuousClock.Instant, now: ContinuousClock.Instant)
        -> ScreenChange? {
        guard moment >= since, moment >= now - WatchTiming.memory else {
            return ScreenChange(display: display, areas: [bounds], firstAt: moment, lastAt: now)
        }
        let new = Array(changes(after: moment))
        guard let first = new.first, let last = new.last else { return nil }
        return ScreenChange(display: display, areas: Self.joined(new), firstAt: first.at, lastAt: last.at)
    }

    /// Where something changed after `moment`, as far as it is remembered.
    func areas(after moment: ContinuousClock.Instant) -> [PixelRect] { Self.joined(Array(changes(after: moment))) }

    private static func joined(_ entries: [Entry]) -> [PixelRect] { entries.reduce([]) { ChangeAreas.joined($0 + $1.areas) } }

    /// The same as `last`, but a cursor that blinks where it has blinked before is no change. The end of a bar that grows is always a little further on.
    func lastMotion(after moment: ContinuousClock.Instant) -> ContinuousClock.Instant? {
        let new = changes(after: moment)
        return new.last { entry in
            entry.areas.contains { area in
                !RestlessPlaces.isThin(area) || !new.contains { $0.at < entry.at && $0.areas.contains { RestlessPlaces.isThin($0) && $0.contains(area) } }
            }
        }?.at
    }

    /// The first change after `moment` and no later than `end`, of all areas or of those that touch `place`.
    func first(after moment: ContinuousClock.Instant, until end: ContinuousClock.Instant, in place: PixelRect? = nil)
        -> Entry? {
        changes(after: moment, in: place).first { $0.at <= end }
    }

    /// When the last change after `moment` was.
    func last(after moment: ContinuousClock.Instant, in place: PixelRect? = nil) -> ContinuousClock.Instant? {
        changes(after: moment, in: place).last?.at
    }

    /// The blinking cursors at that moment.
    func cursors(at moment: ContinuousClock.Instant) -> [PixelRect] {
        RestlessPlaces(before: moment, in: entries, since: since).cursors
    }

    /// Looks at an entry only when it is asked for.
    private func changes(after moment: ContinuousClock.Instant, in place: PixelRect? = nil)
        -> some BidirectionalCollection<Entry> {
        let restless = RestlessPlaces(before: moment, in: entries, since: since)
        let start = entries.firstIndex { $0.at > moment } ?? entries.endIndex
        return entries[start...].lazy.compactMap { entry in
            let areas = entry.areas.filter { area in
                (place.map { $0.intersection(area) != nil } ?? true) && !restless.hold(area)
            }
            return areas.isEmpty ? nil : Entry(areas: areas, at: entry.at)
        }
    }
}
