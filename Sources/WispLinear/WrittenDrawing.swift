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
    /// How much wider than high a picture may get.
    private static let widest: CGFloat = 1.62
    private static let faint: CGFloat = 0.42
    /// How far a name at its side stays away from it, and how much room one above it takes.
    private static let away: CGFloat = 34, lineHeight: CGFloat = 18

    /// Nil for a name that is a stamp of somebody else.
    static func marks(_ word: String, at spot: Spot, height: Double, _ figure: Figure, _ brush: Brush) -> [InkMark]? {
        guard let drawing = drawing(word, height: height, isNamed: !figure.label.isEmpty, in: brush.room) else { return nil }
        let marks = drawing.marks(around: brush.room.point(spot), figure, brush)
        return figure.isFaint ? marks.map { $0.faded(faint) } : marks
    }

    private static func drawing(_ word: String, height: Double, isNamed: Bool, in room: StageRoom) -> (any WrittenDrawing)? {
        // A name stands above it, and it stays in the middle of its place.
        let high = min(CGFloat(height) * room.scale.height, room.area.height) - (isNamed ? lineHeight * 2.6 : 0)
        let box = CGSize(width: min(high * widest, room.area.width), height: high)
        return known.value(Key(word: word, width: box.width.rounded(), height: box.height.rounded())) { make(word, box) }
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

    /// Next to it rather than on it: above it where there is room, and otherwise at its left side.
    static func nameSpots(_ word: String, at spot: Spot, height: Double, in room: StageRoom) -> [Spot]? {
        guard let drawing = drawing(word, height: height, isNamed: true, in: room) else { return nil }
        let (middle, half) = (room.point(spot), CGSize(width: drawing.size.width / 2, height: drawing.size.height / 2))
        let top = CGPoint(x: middle.x - 12, y: middle.y - half.height - 2)
        let sides = [CGPoint(x: middle.x - half.width - away, y: middle.y), CGPoint(x: middle.x + half.width, y: middle.y)]
        return ((top.y - lineHeight > room.area.minY ? [top] : []) + sides).map(room.spot)
    }
}
