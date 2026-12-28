import CoreGraphics
import WispCanvas

/// Where the names and the numbers of a stage stand.
///
/// All that is on the board when the next words come is one round. Its names are placed together, clear of every line and drawing of that round, and
/// from then on they stay: what comes later finds its own place. During a play a name travels with its thing, see `NamePlay`.
struct NamePlan: Sendable {
    enum Kind: Sendable {
        /// Words that stand on their own are where they were put.
        case fixed
        /// Under its drawing.
        case stamp
        /// In the middle of a shape if there is room, and next to it if not.
        case inside
        case beside
        /// A number, which has no place of its own.
        case number
    }

    enum Seat: Equatable, Sendable {
        /// The number of its place among `labelPlaces`.
        case at(place: Int)
        /// The number of the spot among `labelSpots`, and the way from there to the middle of the name, in points.
        case beside(spot: Int, way: CGVector)
        /// A number in the strip under the picture.
        case row(CGRect)
        /// No room beside its line: a small number stands on the line, and the words under the picture.
        case noted(Int, on: CGPoint, CGRect)
    }

    struct Name {
        let id: String
        let kind: Kind
        let size: CGSize
        /// Next to what it may stand.
        let spots: [CGPoint]
        /// Where its middle may be. These come before the spots.
        var places: [CGPoint] = []
        /// The plot it belongs to, if there are two.
        let area: CGRect
        /// For the arrows of a sketch: the middle of the line, and the size of the words in one row.
        var note: (middle: CGPoint, size: CGSize)?
    }

    typealias Option = (seat: Seat, frame: CGRect)

    private enum Cost {
        static let gap: CGFloat = 8
        /// For a square point of another name, of a drawing, and of what lies outside of the picture.
        static let name: CGFloat = 2, close: CGFloat = 0.35, body: CGFloat = 6, outside: CGFloat = 4
        /// For a point of a line that runs through the name.
        static let line: CGFloat = 14
        /// For being the next best place, and for being further away than usual.
        static let rank: CGFloat = 2.2, far: CGFloat = 26
        /// Worse than this, the words go under the picture.
        static let most: CGFloat = 420
    }

    static let rowGap: CGFloat = 20
    /// The right end of the strip belongs to the button and the controls of the player.
    static let controls: CGFloat = 150
    private static let noteStyleGap: CGFloat = 22
    private static let mostSpots = 6
    private static let rounds = 2
    private static let sides: [CGVector] = [
        CGVector(dx: 1, dy: -1), CGVector(dx: -1, dy: -1), CGVector(dx: 1, dy: 1), CGVector(dx: -1, dy: 1),
        CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: -1), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: 1),
    ]

    private(set) var seats: [String: Seat] = [:]
    /// Of the finished picture.
    private(set) var frames: [String: CGRect] = [:]
    private var rows: [CGRect] = []
    private var notes = 0
    /// The part of the title's line that is still free.
    private var besideTitle: CGRect
    private let foot: CGRect

    /// `taken` are the numbers of the axes and whatever else is written already.
    init(in page: InkPage, taken: [CGRect] = []) {
        (foot, besideTitle) = (page.foot, page.besideTitle)
        for (index, frame) in taken.enumerated() { frames["@taken \(index)"] = frame }
    }

    static func frame(_ spot: CGPoint, _ way: CGVector, _ size: CGSize) -> CGRect {
        CGRect(x: spot.x + way.dx - size.width / 2, y: spot.y + way.dy - size.height / 2, width: size.width, height: size.height)
    }

    // MARK: - One round

    /// Places the names of a round. `ink` and `bodies` are all lines and drawings that are there now.
    mutating func seat(_ names: [Name], ink: InkMap, bodies: [CGRect]) {
        seatNumbers(names.filter { $0.kind == .number })
        // Whoever has fewer places to choose from comes first.
        let words = [Kind.fixed, .stamp, .inside, .beside].flatMap { kind in names.filter { $0.kind == kind } }
        let options = words.map { Self.options(for: $0) }
        for round in 0 ... Self.rounds {
            for (name, options) in zip(words, options) where !(round > 0 && name.kind == .fixed) {
                let others = frames.filter { $0.key != name.id }.map(\.value)
                let rated = options.map { ($0, cost: cost(of: $0.frame, for: name, others, ink, bodies)) }.enumerated().map { ($1.0, cost: $1.cost + Self.rank($0, name)) }
                guard let best = rated.min(by: { $0.cost < $1.cost }) else { continue }
                if round == Self.rounds, best.cost > Cost.most, note(name) { continue }
                (seats[name.id], frames[name.id]) = (best.0.seat, best.0.frame)
            }
        }
    }

    private static func rank(_ index: Int, _ name: Name) -> CGFloat {
        // The name of a drawing stands where one looks for it, unless that is really taken.
        if name.kind == .stamp { return CGFloat(index) * Cost.far * 2 }
        // The name of a line has its places in rings, each of them further away from the line.
        if name.note != nil, index < name.places.count { return CGFloat(index) * Cost.rank + CGFloat(index * 3 / max(name.places.count, 1)) * Cost.far }
        // The second ring around a spot begins when the first one was tried for all of them.
        let near = name.places.count + (name.kind == .beside ? 0 : 1) + min(name.spots.count, mostSpots) * sides.count
        return CGFloat(index) * Cost.rank + (index >= near ? Cost.far : 0)
    }

    /// Nothing for a thing that is not on the paper.
    static func options(for name: Name) -> [Option] {
        let paper = name.area.insetBy(dx: -5, dy: -5)
        return allOptions(for: name).filter { option in
            switch option.seat {
            case let .at(place): return paper.contains(name.places[place])
            case let .beside(spot, _): return paper.contains(name.spots[spot])
            case .row, .noted: return true
            }
        }
    }

    static func allOptions(for name: Name) -> [Option] {
        let exact = name.places.enumerated().filter(\.element.isFinite).map { (Seat.at(place: $0), frame($1, .zero, name.size)) }
        // The name of a drawing stands right on one of its spots, the words of a shape in its middle.
        let middle = name.kind == .beside ? [] : name.spots.prefix(name.kind == .stamp ? mostSpots : 1).indices.filter { name.spots[$0].isFinite }.map { (spot: $0, way: CGVector.zero) }
        let isFree = name.kind == .inside || name.kind == .beside
        let around = isFree ? around(name.spots, name.size, Cost.gap) + around(name.spots, name.size, Cost.gap * 2.4) : []
        return exact + (middle + around).map { (.beside(spot: $0.spot, way: $0.way), frame(name.spots[$0.spot], $0.way, name.size)) }
    }

    private static func around(_ spots: [CGPoint], _ size: CGSize, _ gap: CGFloat) -> [(spot: Int, way: CGVector)] {
        spots.prefix(mostSpots).indices.filter { spots[$0].isFinite }.flatMap { spot in
            sides.map { side in
                let isCorner = side.dx != 0 && side.dy != 0
                let (across, up) = isCorner ? (gap * 0.6, gap * 0.3) : (gap, gap * 0.6)
                return (spot, CGVector(dx: side.dx * (size.width / 2 + across), dy: side.dy * (size.height / 2 + up)))
            }
        }
    }

    private func cost(of frame: CGRect, for name: Name, _ others: [CGRect], _ ink: InkMap, _ bodies: [CGRect]) -> CGFloat {
        let outside = Self.size(frame) - Self.size(frame.intersection(name.area.insetBy(dx: -8, dy: -8)))
        return Self.conflict(frame, others, ink, bodies) + outside * Cost.outside
    }

    /// How much a name at this place is in the way of others.
    static func conflict(_ frame: CGRect, _ others: [CGRect], _ ink: InkMap, _ bodies: [CGRect]) -> CGFloat {
        // Two that stand close to each other read like one. That is worse than a longer way, but not by much.
        let covered = others.reduce(0) { $0 + size($1.intersection(frame)) + size($1.insetBy(dx: -18, dy: -3).intersection(frame)) * Cost.close }
        let drawn = bodies.reduce(0) { $0 + size($1.intersection(frame)) }
        return covered * Cost.name + drawn * Cost.body + ink.length(in: frame.insetBy(dx: -3, dy: 1)) * Cost.line
    }

    private static func size(_ rect: CGRect) -> CGFloat { rect.isNull ? 0 : rect.width * rect.height }

    // MARK: - Under the picture

    private var rowEnd: CGFloat { rows.filter { $0.intersects(foot) }.map(\.maxX).max().map { $0 + Self.rowGap } ?? foot.minX }

    /// In the strip under the picture, next to each other. When not all of a round fit there, all of them go to the right of the title, so that numbers
    /// that are to be compared stay together. When that is too narrow as well, both are filled, and only then comes a row over the picture.
    private mutating func seatNumbers(_ names: [Name]) {
        guard !names.isEmpty else { return }
        let width = names.reduce(-Self.rowGap) { $0 + $1.size.width + Self.rowGap }
        let isAbove = rowEnd + width > foot.maxX - Self.controls && width <= besideTitle.width
        if isAbove { besideTitle = CGRect(x: besideTitle.maxX - width, y: besideTitle.minY, width: width, height: besideTitle.height) }
        for name in names {
            let isFull = rowEnd + name.size.width > foot.maxX - Self.controls
            let frame = isAbove ? besideTitle(name.size, isRight: false) : isFull && name.size.width <= besideTitle.width ? besideTitle(name.size, isRight: true) : nextInRow(name.size)
            (seats[name.id], frames[name.id]) = (.row(frame), frame)
        }
        // What stands there takes the whole line.
        if isAbove { besideTitle.size.width = 0 }
    }

    /// Takes its part of the line of the title, from the left or from the right.
    private mutating func besideTitle(_ size: CGSize, isRight: Bool) -> CGRect {
        let line = besideTitle, left = isRight ? line.maxX - size.width : line.minX
        besideTitle = CGRect(x: isRight ? line.minX : line.minX + size.width + Self.rowGap, y: line.minY, width: max(0, line.width - size.width - Self.rowGap), height: line.height)
        return CGRect(origin: CGPoint(x: left, y: line.midY - size.height / 2), size: size)
    }

    private mutating func nextInRow(_ size: CGSize) -> CGRect {
        let last = rows.last ?? CGRect(x: foot.minX - Self.rowGap, y: foot.midY - size.height / 2, width: 0, height: size.height)
        let isFull = last.maxX + Self.rowGap + size.width > foot.maxX - Self.controls
        let corner = isFull ? CGPoint(x: foot.minX, y: last.minY - size.height - 2) : CGPoint(x: last.maxX + Self.rowGap, y: last.midY - size.height / 2)
        rows.append(CGRect(origin: corner, size: size))
        return CGRect(origin: corner, size: size)
    }

    private mutating func note(_ name: Name) -> Bool {
        guard let note = name.note else { return false }
        let size = CGSize(width: note.size.width + Self.noteStyleGap, height: note.size.height)
        guard rowEnd + size.width <= foot.maxX - Self.controls else { return false }
        let frame = CGRect(origin: CGPoint(x: rowEnd, y: foot.midY - size.height / 2), size: size)
        rows.append(frame)
        notes += 1
        seats[name.id] = .noted(notes, on: note.middle, frame)
        frames[name.id] = CGRect(x: note.middle.x - 9, y: note.middle.y - 9, width: 18, height: 18)
        return true
    }

    /// What is left of the strip between the numbers and the controls, for a caption.
    var captionFrame: CGRect { CGRect(x: rowEnd, y: foot.minY, width: max(0, foot.maxX - Self.controls - rowEnd), height: foot.height) }
}
