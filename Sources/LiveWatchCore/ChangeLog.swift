import CoreGraphics

/// What changed on one display and when, over the last seconds. Knows which of it moves by itself.
struct ChangeLog: Equatable, Sendable {
    /// The changes of one frame.
    struct Entry: Equatable, Sendable {
        let areas: [PixelRect]
        /// When the frame was captured.
        let at: ContinuousClock.Instant
    }

    /// Longer than `WatchTiming.memory`: what moves by itself shows in the seconds before the moment that is asked about.
    private static let kept = WatchTiming.memory + RestlessPlaces.needed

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
        let areas = new.reduce([]) { ChangeAreas.joined($0 + $1.areas) }
        return ScreenChange(display: display, areas: areas, firstAt: first.at, lastAt: last.at)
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

/// What moves by itself: places that changed in each of the seconds before a moment.
private struct RestlessPlaces {
    /// How long before a moment it has to have been watching.
    static let watched = WatchTiming.restlessStretch * WatchTiming.restlessStretches
    /// A clock ticks every second, but the frames that show it come a little early or late. Without this a second could stay
    /// empty.
    private static let slack = WatchTiming.still
    static let needed = watched + slack

    /// Areas closer together than this belong to the same place. A calm video changes in small pieces, each time in others.
    private static let gap = 64
    /// A digit or a turning wheel never changes at exactly the same pixels, so there is some room around a place.
    private static let room = 12
    /// A place up to this wide is a blinking cursor. That one stays where it is, and a letter typed there is news.
    private static let thin = 4
    private static let roomAroundThin = 1

    /// For each of the seconds the places that changed. Empty when it has not been watching long enough.
    private let stretches: [[PixelRect]]

    init(before moment: ContinuousClock.Instant, in entries: [ChangeLog.Entry], since: ContinuousClock.Instant) {
        guard since <= moment - Self.watched else {
            stretches = []
            return
        }
        stretches = (0..<WatchTiming.restlessStretches).map { index in
            let end = moment - WatchTiming.restlessStretch * index
            let start = end - WatchTiming.restlessStretch - Self.slack
            let areas = entries.filter { $0.at > start && $0.at <= end }.flatMap(\.areas)
            return ChangeAreas.grouped(areas, gap: Self.gap).map(Self.withRoom)
        }
    }

    func hold(_ area: PixelRect) -> Bool {
        !stretches.isEmpty && stretches.allSatisfy { places in places.contains { $0.contains(area) } }
    }

    private static func withRoom(_ place: PixelRect) -> PixelRect {
        place.padded(by: min(place.width, place.height) <= thin ? roomAroundThin : room)
    }
}
