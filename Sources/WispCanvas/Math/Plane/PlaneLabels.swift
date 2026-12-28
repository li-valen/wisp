import CoreGraphics
import simd

/// Finds a place for every label on a plane. No label ever lies on another one, and one without a place is left out.
///
/// The labels of the start and of the end are never there at the same time, so those may share a place.
struct PlaneLabels {
    /// What a label is about, and where it may stand, the best place first.
    private struct Wish {
        let id: String
        let text: LabelText
        /// What the text says, as it was written.
        let source: String
        let tint: LaidOutPlane.Tint
        let shown: LaidOutPlane.Shown
        /// The middle of the label.
        let places: [CGPoint]
        /// Left out rather than put where a line runs through it.
        var isOptional = false
        /// It belongs to an arrow, and in the image of the square it would look like the name of that.
        var isOutside = false
    }

    private enum Metrics {
        static let widest: CGFloat = 150
        /// Paper around the letters, which keeps the grid off them.
        static let halo = CGSize(width: 4, height: 1)
        /// From the edge of the square.
        static let edge: CGFloat = 3
        /// From the tip of an arrow to its label, then further away when that place is taken.
        static let fromTip: [CGFloat] = [7, 15, 26, 40]
        static let turns: [CGFloat] = [0, 0.7, -0.7, 1.4, -1.4, 2.1, -2.1, 3.14]
        static let besideLine: CGFloat = 6
        /// From where a line leaves the square.
        static let alongLine: [CGFloat] = [8, 34, 64, 100]
        /// How far apart the points are that stand for the ink a label should keep off.
        static let sample: CGFloat = 4
        /// How much worse a place gets with each of those points on it, next to the one after it.
        static let inkCost = 7.0
        /// And with standing in the image of the square.
        static let insideCost = 30.0
    }

    private let plane: PlaneFrame
    private let matrix: Matrix2
    private let facts: MatrixFacts
    private let vectors: [PlaneVector]
    /// The ink at the start and at the end, as points.
    private let inkBefore: [CGPoint]
    private let inkAfter: [CGPoint]
    /// The square at the start and at the end.
    private let squareBefore: CGPath, squareAfter: CGPath

    init(plane: PlaneFrame, matrix: Matrix2, facts: MatrixFacts, vectors: [PlaneVector]) {
        (self.plane, self.matrix, self.facts, self.vectors) = (plane, matrix, facts, vectors)
        let map = matrix.map
        let directions = facts.eigenlines.map(\.direction) + [facts.image, facts.kernel].compactMap { $0 }
        let lines = directions.map { plane.ends(of: $0) } + vectors.map { (plane.place(.zero), plane.place($0.point)) }
        func square(_ map: simd_double2x2) -> [(CGPoint, CGPoint)] {
            let corners = [.zero, map.columns.0, map.columns.0 + map.columns.1, map.columns.1].map(plane.place)
            return corners.indices.map { (corners[$0], corners[($0 + 1) % 4]) }
        }
        let images = vectors.map { (plane.place(.zero), plane.place(map * $0.point)) }
        (squareBefore, squareAfter) = (PlanePaper.square(matrix_identity_double2x2, plane), PlanePaper.square(map, plane))
        inkBefore = (lines + square(matrix_identity_double2x2)).flatMap { Self.points(from: $0, to: $1, in: plane.frame) }
        inkAfter = (lines + square(map) + images).flatMap { Self.points(from: $0, to: $1, in: plane.frame) }
    }

    /// The most important ones first, because they get the best places.
    var all: [LaidOutPlane.Label] {
        let wishes = lineWishes + vectorWishes + basisWishes(.after) + imageWishes + [areaWish(.after)] + basisWishes(.before) + [areaWish(.before)]
        let named = wishes.reduce(into: []) { placed, wish in placed += [place(wish, besides: placed)].compactMap { $0 } }
        return tickWishes.reduce(named) { placed, axis in placed + axis.lazy.compactMap { place($0, besides: placed) }.prefix(1) }
    }

    // MARK: Finding a place

    private func place(_ wish: Wish, besides placed: [LaidOutPlane.Label]) -> LaidOutPlane.Label? {
        let taken = placed.filter { $0.shown == wish.shown || $0.shown == .always || wish.shown == .always }.map(\.frame)
        let room = plane.frame.insetBy(dx: Metrics.edge, dy: Metrics.edge)
        let ink = wish.shown == .before ? inkBefore : wish.shown == .after ? inkAfter : inkBefore + inkAfter
        let size = CGSize(width: wish.text.size.width + Metrics.halo.width * 2, height: wish.text.size.height + Metrics.halo.height * 2)
        let frames = wish.places.enumerated().compactMap { index, middle -> (frame: CGRect, cost: Double)? in
            let frame = CGRect(center: middle, size: size)
            guard room.contains(frame), !taken.contains(where: frame.intersects) else { return nil }
            let crossings = ink.reduce(0) { $0 + (frame.contains($1) ? 1 : 0) }
            let isInside = wish.isOutside && (wish.shown == .before ? squareBefore : squareAfter).contains(middle)
            return wish.isOptional && crossings > 0 ? nil : (frame, Double(crossings) * Metrics.inkCost + Double(index) + (isInside ? Metrics.insideCost : 0))
        }
        return frames.min { $0.cost < $1.cost }.map {
            LaidOutPlane.Label(id: wish.id, text: wish.text, source: wish.source, frame: $0.frame, tint: wish.tint, shown: wish.shown)
        }
    }

    private static func points(from start: CGPoint, to end: CGPoint, in frame: CGRect) -> [CGPoint] {
        guard let part = PlaneStroke.part(from: start, to: end, within: frame) else { return [] }
        let (first, last) = (start.moved(toward: end, by: part.lowerBound), start.moved(toward: end, by: part.upperBound))
        let count = max(1, Int(first.distance(to: last) / Metrics.sample))
        return (0 ... count).map { first.moved(toward: last, by: CGFloat($0) / CGFloat(count)) }
    }

    private func text(_ label: String) -> LabelText { LabelText(label, type: .node(.note), width: Metrics.widest, height: 60, isCentered: true) }

    // MARK: Places

    /// Around the tip of an arrow, straight ahead first. The label of an arrow that is cut stands where it leaves the square.
    private func places(around tip: SIMD2<Double>, size: CGSize, fallback: SIMD2<Double>) -> [CGPoint] {
        let direction = simd_length(tip) > 0.01 ? simd_normalize(tip) : simd_normalize(fallback)
        let (origin, end) = (plane.place(.zero), plane.place(tip))
        let inner = plane.frame.insetBy(dx: size.width / 2 + 12, dy: size.height / 2 + 12)
        let part = PlaneStroke.part(from: origin, to: end, within: inner)
        let isCut = !plane.frame.contains(end)
        let spot = isCut ? origin.moved(toward: end, by: part?.upperBound ?? 0) : end
        return Metrics.fromTip.flatMap { distance in
            Metrics.turns.dropFirst(isCut ? 3 : 0).map { turn in
                let way = Self.turned(CGPoint(x: direction.x, y: -direction.y), by: turn)
                return spot + way * (Self.support(size, way) + distance)
            }
        }
    }

    /// Near both ends of a line through the origin, on either side of it.
    private func places(along direction: SIMD2<Double>, size: CGSize) -> [CGPoint] {
        let ends = plane.ends(of: direction)
        return Metrics.alongLine.flatMap { inset in
            [(ends.0, ends.1), (ends.1, ends.0)].flatMap { end, other -> [CGPoint] in
                let back = (other - end) * (1 / max(end.distance(to: other), 1))
                let side = CGPoint(x: back.y, y: -back.x)
                let start = end + back * (Self.halfLength(size, along: back) + inset)
                return [1, -1].map { start + side * ($0 * (Self.halfLength(size, along: side) + Metrics.besideLine)) }
            }
        }
    }

    /// Half of the shadow that a box casts on a line, so that no corner of it reaches over one.
    private static func halfLength(_ size: CGSize, along way: CGPoint) -> CGFloat { (abs(way.x) * size.width + abs(way.y) * size.height) / 2 }

    /// From the middle of a box to its edge.
    private static func support(_ size: CGSize, _ way: CGPoint) -> CGFloat { min(size.width / 2 / max(abs(way.x), 0.001), size.height / 2 / max(abs(way.y), 0.001)) }

    private static func turned(_ way: CGPoint, by angle: CGFloat) -> CGPoint {
        CGPoint(x: way.x * cos(angle) - way.y * sin(angle), y: way.x * sin(angle) + way.y * cos(angle))
    }

    // MARK: What there is to say

    /// The factor of each line that stays. For rank 1, the two that say where everything goes.
    private var lineWishes: [Wish] {
        func wish(_ id: String, _ label: String, _ direction: SIMD2<Double>) -> Wish {
            let text = text(label)
            return Wish(id: id, text: text, source: label, tint: .line, shown: .always, places: places(along: direction, size: text.size))
        }
        guard facts.rank == 1, let image = facts.image, let kernel = facts.kernel else {
            return facts.eigenlines.enumerated().map { wish("line\($0)", $1.factor.factor, $1.direction) }
        }
        guard facts.eigenlines.count > 1, let line = facts.eigenlines.first(where: { $0.factor.value != 0 }) else {
            return [wish("kernel", "image and kernel, \u{D7}$0$", kernel)]
        }
        return [wish("image", "image, \(line.factor.factor)", image), wish("kernel", "kernel, \u{D7}$0$", kernel)]
    }

    private func basisWishes(_ shown: LaidOutPlane.Shown) -> [Wish] {
        let map = shown == .after ? matrix.map : matrix_identity_double2x2
        let columns = [(matrix.a, matrix.c), (matrix.b, matrix.d)].map { PlaneValue.point(PlaneValue($0), PlaneValue($1)) }
        let ends = shown == .after ? columns : ["(1, 0)", "(0, 1)"]
        return [(map.columns.0, SIMD2(1.0, -1), LaidOutPlane.Tint.first), (map.columns.1, [-1, 1], .second)].enumerated().map { index, arrow in
            let text = text("$\(ends[index])$")
            let id = "basis\(index)" + (shown == .after ? "" : "-start")
            return Wish(id: id, text: text, source: ends[index], tint: arrow.2, shown: shown, places: places(around: arrow.0, size: text.size, fallback: arrow.1), isOutside: true)
        }
    }

    private var vectorWishes: [Wish] {
        vectors.filter { !$0.label.isEmpty }.map { vector in
            let text = text(vector.name)
            return Wish(id: "vector " + vector.id, text: text, source: vector.name, tint: .soft, shown: .always, places: places(around: vector.point, size: text.size, fallback: [1, 1]))
        }
    }

    private var imageWishes: [Wish] {
        vectors.filter { $0.basisIndex == nil }.map { vector in
            let ends = matrix.image(of: vector)
            let source = PlaneValue.point(ends[0], ends[1]), text = text("$\(source)$")
            let places = places(around: matrix.map * vector.point, size: text.size, fallback: [1, 1])
            return Wish(id: "image " + vector.id, text: text, source: source, tint: .ink, shown: .after, places: places, isOutside: true)
        }
    }

    /// Inside of the square when there is room, or else around its far corner.
    private func areaWish(_ shown: LaidOutPlane.Shown) -> Wish {
        let map = shown == .after ? matrix.map : matrix_identity_double2x2
        let source = shown == .after ? facts.area : "area $1$", text = text(source)
        let inside = [(0.5, 0.5), (0.42, 0.42), (0.58, 0.58), (0.35, 0.6), (0.6, 0.35)].map { plane.place(map * SIMD2($0.0, $0.1)) }
        let corner = map.columns.0 + map.columns.1
        return Wish(
            id: shown == .after ? "area" : "area-start", text: text, source: source, tint: .note, shown: shown,
            places: inside + places(around: corner, size: text.size, fallback: [1, 1]) + places(around: corner * 0.5, size: text.size, fallback: [1, 1])
        )
    }

    /// One number on each axis when a cell of the grid is more than one, at the first line where nothing is in the way.
    private var tickWishes: [[Wish]] {
        guard plane.step > 1 else { return [] }
        return [(SIMD2(1.0, 0), CGPoint(x: 0, y: 1)), (SIMD2(0, 1), CGPoint(x: -1, y: 0))].map { axis, side in
            (1 ... max(1, Int(plane.reach / plane.step))).map { line in
                let value = Double(line) * plane.step
                let text = text("$\(Int(value))$")
                let places = [side, side * -1].map { plane.place(axis * value) + $0 * (Self.support(text.size, $0) + 6) }
                return Wish(id: axis.x > 0 ? "tick x" : "tick y", text: text, source: "\(Int(value))", tint: .soft, shown: .always, places: places, isOptional: true)
            }
        }
    }
}

private extension PlaneVector {
    /// How its label is set. A name such as v or w1 looks as it does in a formula.
    var name: String {
        guard let letter = label.first, letter.isLetter, letter.isASCII, label.dropFirst().allSatisfy({ $0.isASCII && $0.isNumber }) else { return label }
        return label.count == 1 ? "$\(label)$" : "$\(letter)_{\(label.dropFirst())}$"
    }
}

extension MatrixFacts {
    /// What became of the unit square.
    var area: String {
        guard rank == 2 else { return "flat, area $0$" }
        return "area $\(determinant.size.mark)$" + (determinant.value < 0 ? ", flipped" : "")
    }
}
