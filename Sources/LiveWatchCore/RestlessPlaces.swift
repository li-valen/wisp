/// What moves by itself: places that changed in each of the seconds before a moment.
struct RestlessPlaces {
    /// How long before a moment it has to have been watching.
    static let watched = WatchTiming.restlessStretch * WatchTiming.restlessStretches
    /// A clock ticks every second, but the frames that show it come a little early or late. Without this a second could stay
    /// empty.
    private static let slack = WatchTiming.still
    static let needed = watched + slack

    /// For each of the seconds the places that changed. Empty when it has not been watching long enough.
    private let stretches: [[RestlessPlace]]

    init(before moment: ContinuousClock.Instant, in entries: [ChangeLog.Entry], since: ContinuousClock.Instant) {
        guard since <= moment - Self.watched else {
            stretches = []
            return
        }
        stretches = (0..<WatchTiming.restlessStretches).map { index in
            let end = moment - WatchTiming.restlessStretch * index
            let start = end - WatchTiming.restlessStretch - Self.slack
            return RestlessPlace.places(of: entries.filter { $0.at > start && $0.at <= end }.flatMap(\.areas))
        }
    }

    /// As narrow as a cursor.
    static func isThin(_ area: PixelRect) -> Bool { area.width <= RestlessPlace.thin && area.height > area.width }

    func hold(_ area: PixelRect) -> Bool {
        !stretches.isEmpty && stretches.allSatisfy { places in places.contains { $0.holds(area) } }
    }

    /// The blinking cursors among them, with their room.
    var cursors: [PixelRect] {
        (stretches.first ?? []).filter(\.isThin).map(\.box).filter(hold)
    }
}

/// Changes close to each other within one second.
private struct RestlessPlace {
    /// Areas closer together than this belong to the same place. A calm video changes in small pieces, each time in others.
    private static let gap = 64
    /// A digit or a turning wheel never changes at exactly the same pixels, so there is some room around a place.
    private static let room = 12
    /// A place up to this wide is a blinking cursor. That one stays where it is, and a letter typed there is news.
    static let thin = 4
    private static let roomAroundThin = 1

    /// With the room.
    let box: PixelRect
    let isThin: Bool
    /// Where in the box something moved. The box alone can take in much where nothing ever did: a banner along the top and a
    /// picture down the side have the whole page between them. Nil when one area is all of it.
    private let moved: CellMask?

    static func places(of areas: [PixelRect]) -> [RestlessPlace] {
        ChangeAreas.grouped(areas, gap: gap).map { box in
            RestlessPlace(box, pieces: areas.contains(box) ? [] : areas.filter { box.contains($0) })
        }
    }

    private init(_ place: PixelRect, pieces: [PixelRect]) {
        isThin = min(place.width, place.height) <= Self.thin
        let box = place.padded(by: isThin ? Self.roomAroundThin : Self.room)
        self.box = box
        moved = pieces.isEmpty ? nil : CellMask(of: box, around: pieces, reach: Self.gap)
    }

    func holds(_ area: PixelRect) -> Bool {
        box.contains(area) && (moved?.covers(area) ?? true)
    }
}

/// The squares of an area that lie close to one of some pieces.
private struct CellMask {
    private static let side = 16

    private let box: PixelRect
    private let columns: Int
    private let marks: [Bool]

    init(of box: PixelRect, around pieces: [PixelRect], reach: Int) {
        let (columns, rows) = (Self.cells(box.width), Self.cells(box.height))
        var marks = [Bool](repeating: false, count: columns * rows)
        for near in pieces.lazy.compactMap({ $0.padded(by: reach).intersection(box) }) {
            let across = Self.touched(near.x - box.x, near.width)
            for row in Self.touched(near.y - box.y, near.height) {
                for column in across { marks[row * columns + column] = true }
            }
        }
        (self.box, self.columns, self.marks) = (box, columns, marks)
    }

    /// The area has to lie in the box.
    func covers(_ area: PixelRect) -> Bool {
        let across = Self.touched(area.x - box.x, area.width)
        return Self.touched(area.y - box.y, area.height).allSatisfy { row in
            across.allSatisfy { marks[row * columns + $0] }
        }
    }

    private static func cells(_ length: Int) -> Int { (length + side - 1) / side }

    private static func touched(_ start: Int, _ length: Int) -> Range<Int> { (start / side)..<cells(start + length) }
}
