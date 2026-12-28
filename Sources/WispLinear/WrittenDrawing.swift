import CoreGraphics
import WispCanvas
import WispVisuals

/// A picture that is written in one word, where a stamp has its name:
///
///     @put s stamp (1,2,3)(4,5) 0,0 5              where a permutation sends each number
///     @put c stamp z12/4 0,0 5                     the cosets of a subgroup, also d4/r2, s4/v4, s\d4
///     @put g stamp d4 0,0 5                        every symmetry of a polygon
///     @put T stamp space:[1,0,0;0,1,0;0,0,0]b(1,2,2) 0,0 5     what a matrix does to space
///
/// `@move trace s` shows how it comes about: the numbers walk, the polygons turn, one coset grows out of the other, the matrix moves space.
/// How far the pen has come is how much of that is done, so the whole picture is there without a step.
protocol WrittenDrawing: Sendable {
    /// In points. The place of the stamp is its middle.
    var size: CGSize { get }
    func marks(around middle: CGPoint, _ figure: Figure, _ brush: Brush) -> [InkMark]
}

enum Written {
    private struct Key: Hashable, Sendable { let word: String, width: Double, height: Double }

    /// Laid out once for each word and size. A frame only asks where things are.
    private static let known = Shelf<Key, (any WrittenDrawing)?>(most: 60)
    private static let faint: CGFloat = 0.42
    /// How far a name at its side stays away from it, and how much room one above it takes.
    private static let away: CGFloat = 34, lineHeight: CGFloat = 18

    /// Nil for a name that is a stamp of somebody else.
    static func marks(_ word: String, in seat: WrittenSeats.Seat, _ figure: Figure, _ brush: Brush) -> [InkMark]? {
        guard let (drawing, scale) = drawing(word, isNamed: !figure.label.isEmpty, in: seat) else { return nil }
        let marks = drawing.marks(around: seat.middle, figure, brush).map { $0.scaled(by: scale, from: seat.middle, to: seat.middle) }
        return figure.isFaint ? marks.map { $0.faded(faint) } : marks
    }

    /// Everything in it has a size at which it can be read well. Where there is less room than that takes, the whole picture is made smaller.
    private static func drawing(_ word: String, isNamed: Bool, in seat: WrittenSeats.Seat) -> (any WrittenDrawing, scale: CGFloat)? {
        // A name stands above it, and it stays in the middle of its place.
        let box = CGSize(width: seat.box.width, height: seat.box.height - (isNamed ? lineHeight * 2.6 : 0))
        guard box.width > 20, box.height > 20 else { return nil }
        guard let drawing = known.value(Key(word: word, width: box.width.rounded(), height: box.height.rounded()), { make(word, box) }) else { return nil }
        return (drawing, min(1, box.width / drawing.size.width, box.height / drawing.size.height))
    }

    private static func make(_ word: String, _ box: CGSize) -> (any WrittenDrawing)? {
        if let space = SpaceWord(word) { return SpaceDrawing(space, in: box) }
        if let cycles = CycleWord(word) { return StrandDrawing(cycles, in: box) }
        guard let picture = GroupWord(word) else { return nil }
        switch (picture.group.kind, picture.subgroup) {
        case let (.cyclic(count), _): return ClockDrawing(picture, count: count, in: box)
        case let (.dihedral(count), nil): return SymmetryDrawing(picture.group, count: count, in: box)
        case (.klein, nil), (.quaternion, nil), (.product, nil): return ProductTable(picture.group, in: box)
        default: return ElementTable(picture, in: box)
        }
    }

    /// Whether there is a picture for this word at all.
    static func isKnown(_ word: String) -> Bool { SpaceWord(word) != nil || CycleWord(word) != nil || GroupWord(word) != nil }

    /// Where the drawing is, without its name.
    static func frame(_ word: String, isNamed: Bool, in seat: WrittenSeats.Seat) -> CGRect? {
        drawing(word, isNamed: isNamed, in: seat).map { drawing, scale in
            let size = CGSize(width: drawing.size.width * scale, height: drawing.size.height * scale)
            return CGRect(x: seat.middle.x - size.width / 2, y: seat.middle.y - size.height / 2, width: size.width, height: size.height)
        }
    }

    /// Next to it rather than on it: above it where there is room, and otherwise at its left side.
    static func nameSpots(_ word: String, in seat: WrittenSeats.Seat, _ room: StageRoom) -> [Spot]? {
        guard let frame = frame(word, isNamed: true, in: seat) else { return nil }
        let top = CGPoint(x: frame.midX, y: frame.minY - lineHeight * 0.85)
        let sides = [CGPoint(x: frame.minX - away, y: frame.midY), CGPoint(x: frame.maxX + away, y: frame.midY)]
        return ((top.y - lineHeight / 2 > room.area.minY ? [top] : []) + sides).map(room.spot)
    }
}

/// How much paper each written picture has. Claude knows how high it asked for one to be, but not how wide it gets.
struct WrittenSeats: Sendable {
    struct Seat: Equatable, Sendable {
        let middle: CGPoint
        let box: CGSize
    }

    private struct Neighbor: Sendable {
        let id: String
        let spot: Spot
        /// How high it was asked to be, in steps of the stage. Nil for what has no size of its own.
        let size: Double?
        let isWritten: Bool
    }

    /// How much wider than high a picture may get, and the least that one can read.
    private static let widest: CGFloat = 1.62, least = CGSize(width: 250, height: 150)
    /// Paper between two of them, where an arrow has to have room.
    private static let gap: CGFloat = 26

    private let neighbors: [Neighbor]
    /// It is all there is, so it gets all the paper.
    private let isAlone: Bool

    init() { (neighbors, isAlone) = ([], false) }

    init(_ reel: Reel) {
        let figures = reel.still.figures.filter { figure in if case .number = figure.form { return false } else { return true } }
        neighbors = figures.compactMap { figure in
            switch figure.form {
            case let .stamp(word, spot, size, _): return Neighbor(id: figure.id, spot: spot, size: size, isWritten: WrittenWord(word) != nil)
            case let .dot(spot), let .text(spot): return Neighbor(id: figure.id, spot: spot, size: nil, isWritten: false)
            default: return nil
            }
        }
        isAlone = figures.count == 1 && reel.stage.kind == .sketch
    }

    func seat(of id: String, at spot: Spot, height: Double, in room: StageRoom) -> Seat {
        let area = room.area
        if isAlone { return Seat(middle: CGPoint(x: area.midX, y: area.midY), box: area.size) }
        let place = room.point(spot)
        let wanted = min(CGFloat(height) * room.scale.height, area.height)
        // As wide as it likes, up to half way to its neighbours and to the edge of the paper.
        let free = column(of: id, place, wanted, room)
        let box = CGSize(width: min(wanted * Self.widest, 2 * min(place.x - free.minX, free.maxX - place.x)), height: min(wanted, 2 * min(place.y - free.minY, free.maxY - place.y)))
        guard box.width < Self.least.width || box.height < Self.least.height else { return Seat(middle: place, box: box) }
        // Too small to read. It moves to the middle of the paper that is free around it, and grows as far as that goes.
        let height = max(box.height, min(free.height, Self.least.height * 1.4))
        let middle = CGPoint(x: free.midX, y: max(free.minY + height / 2, min(free.maxY - height / 2, place.y)))
        return Seat(middle: middle, box: CGSize(width: free.width, height: height))
    }

    /// The paper around a place that belongs to nobody else.
    private func column(of id: String, _ place: CGPoint, _ height: CGFloat, _ room: StageRoom) -> CGRect {
        var (left, right, top, foot) = (room.area.minX, room.area.maxX, room.area.minY, room.area.maxY)
        for other in neighbors where other.id != id {
            let there = room.point(other.spot), size = CGFloat(other.size ?? 0) * room.scale.height
            func edge(_ own: CGFloat, _ their: CGFloat) -> CGFloat { other.isWritten ? (own + their) / 2 : their + (their > own ? -size / 2 : size / 2) }
            // Whatever is further away to the side than up or down is a neighbour at the side.
            if abs(there.x - place.x) >= abs(there.y - place.y) {
                guard abs(there.y - place.y) < (size + height) / 2 + Self.gap else { continue }
                if there.x > place.x { right = min(right, edge(place.x, there.x) - Self.gap) } else { left = max(left, edge(place.x, there.x) + Self.gap) }
            } else if there.y > place.y {
                foot = min(foot, edge(place.y, there.y) - Self.gap / 2)
            } else {
                top = max(top, edge(place.y, there.y) + Self.gap / 2)
            }
        }
        (left, top) = (min(left, place.x - 1), min(top, place.y - 1))
        return CGRect(x: left, y: top, width: max(2, right - left), height: max(2, foot - top))
    }
}
