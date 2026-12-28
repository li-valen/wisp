import CoreGraphics
import simd
import WispCanvas
import WispVisuals

/// Draws what is in space with the pen of Wisp, as one camera sees it.
struct SpacePen {
    private enum Shade {
        static let square = 0.15, axis = 0.5, before = 0.34
        /// What is below the floor is seen through the paper of the floor.
        static let below = 0.42
        static let wash = 0.36, line = 0.3
    }

    private enum Weight {
        static let square: CGFloat = 1.15, axis: CGFloat = 1.5, edge: CGFloat = 1.8, arrow: CGFloat = 3, column: CGFloat = 3.1, thin: CGFloat = 1.6, line: CGFloat = 2.4
        static let head: CGFloat = 13
    }

    let camera: SpaceCamera
    let brush: Brush
    let seed: String

    private var theme: CanvasTheme { brush.theme }
    private static let hands = (0 ..< 8).map { InkLine(length: 420, weight: Weight.square, seed: "floor \($0)") }

    private func point(_ place: Place3) -> CGPoint { camera.point(place) }
    private func shade(_ part: Double) -> InkColor { theme.paper.mixed(with: theme.ink, by: part) }

    private func lines(_ ends: [(Place3, Place3)]) -> CGPath {
        let path = CGMutablePath()
        for (index, line) in ends.enumerated() {
            Self.hands[index % Self.hands.count].add(to: path, from: point(line.0), to: point(line.1), within: brush.room.reach)
        }
        return path
    }

    private func stroke(_ from: Place3, _ to: Place3, _ weight: CGFloat, _ color: InkColor, _ name: String) -> [InkMark] {
        brush.room.visible([point(from), point(to)]).map { .pen(.line($0, StageStroke.Grip(weight: weight, wobble: 0.4, entry: 0.85, exit: 1), seed: seed + name), color) }
    }

    private func dashes(_ from: Place3, _ to: Place3, _ weight: CGFloat, _ color: InkColor, on: CGFloat = 5, off: CGFloat = 5) -> [InkMark] {
        brush.room.visible([point(from), point(to)]).flatMap { route in
            StageStroke.dashes(route, StageStroke.Grip(weight: weight, wobble: 0, entry: 1, exit: 1), on: on, off: off, seed: seed).map { .pen($0, color) }
        }
    }

    private func area(_ ring: [Place3], _ color: InkColor) -> [InkMark] {
        let seen = brush.room.visible(ring: ring.map(point))
        return seen.count > 2 ? [.fill(.ring(seen), color)] : []
    }

    // MARK: - The room

    func floor(_ range: (x: ClosedRange<Double>, y: ClosedRange<Double>), _ axes: Place3) -> [InkMark] {
        func whole(_ range: ClosedRange<Double>) -> [Double] { Array(stride(from: range.lowerBound, through: range.upperBound, by: 1)) }
        let squares = whole(range.x).map { (Place3($0, range.y.lowerBound, 0), Place3($0, range.y.upperBound, 0)) }
            + whole(range.y).map { (Place3(range.x.lowerBound, $0, 0), Place3(range.x.upperBound, $0, 0)) }
        let ring = [Place3(range.x.lowerBound, range.y.lowerBound, 0), Place3(range.x.upperBound, range.y.lowerBound, 0), Place3(range.x.upperBound, range.y.upperBound, 0), Place3(range.x.lowerBound, range.y.upperBound, 0)]
        return area(ring, theme.card.opacity(0.7)) + [.fill(lines(squares), shade(Shade.square))]
            + axis(Place3(range.x.lowerBound, 0, 0), Place3(axes.x, 0, 0), "x") + axis(Place3(0, range.y.lowerBound, 0), Place3(0, axes.y, 0), "y")
    }

    func upright(_ height: Double) -> [InkMark] { axis(.zero, Place3(0, 0, height), "z") }

    private func axis(_ from: Place3, _ to: Place3, _ name: String) -> [InkMark] {
        stroke(from, to, Weight.axis, shade(Shade.axis), name) + head(at: to, from: from, 8, 1.4, shade(Shade.axis))
    }

    func origin() -> [InkMark] { [.fill(.disc(point(.zero), 3.4), theme.ink)] }

    private func head(at tip: Place3, from back: Place3, _ length: CGFloat, _ weight: CGFloat, _ color: InkColor) -> [InkMark] {
        let (end, start) = (point(tip), point(back))
        let far = hypot(end.x - start.x, end.y - start.y)
        guard far > 2, brush.room.reach.contains(end) else { return [] }
        let near = end.mixed(with: start, by: 0.5 / far)
        return StageStroke.head(at: end, from: near, length: min(length, far * 0.45), StageStroke.Grip(weight: weight, wobble: 0, exit: 0.65, taper: 6)).map { .pen($0, color) }
    }

    // MARK: - Vectors

    func arrow(_ pointer: SpaceDrawing.Pointer) -> [InkMark] {
        arrow(pointer.tip, pointer.color.map { $0 == 0 ? theme.coral.tint : Hue.number($0, theme).ink } ?? theme.ink, Weight.arrow, pointer.name)
    }

    private func arrow(_ tip: Place3, _ color: InkColor, _ weight: CGFloat, _ name: String) -> [InkMark] {
        let (start, end) = (point(.zero), point(tip))
        guard hypot(end.x - start.x, end.y - start.y) > 1 else { return simd_length(tip) > 1e-6 ? [.fill(.disc(end, weight * 1.5), color)] : [] }
        return stroke(.zero, tip, weight, color, name) + head(at: tip, from: .zero, Weight.head, weight * 0.9, color)
    }

    /// The vector that everything else on the picture comes from.
    func first(_ tip: Place3) -> [InkMark] { arrow(tip, theme.coral.tint, Weight.arrow, "before") }

    /// Two sides of a small square, at a right angle.
    func corner(at place: Place3, _ first: Place3, _ second: Place3) -> [InkMark] {
        let route = [place + first, place + first + second, place + second].map(point)
        return brush.room.visible(route).map { .pen(.line($0, StageStroke.Grip(weight: 1.8, wobble: 0, entry: 1, exit: 1), seed: seed), theme.ink) }
    }

    /// A vector as it was.
    func thin(_ tip: Place3) -> [InkMark] { stroke(.zero, tip, Weight.thin, theme.softInk, "before") + head(at: tip, from: .zero, 9, Weight.thin, theme.softInk) }

    /// Where the light from above puts it on the floor, and how high it is. Without this nobody could tell where in space it points.
    func shadow(_ tip: Place3) -> [InkMark] {
        let foot = Place3(tip.x, tip.y, 0)
        guard abs(tip.z) > 1e-6 else { return [] }
        let color = theme.ink.opacity(0.13)
        let line = simd_length(foot) > 1e-6 ? brush.room.visible([point(.zero), point(foot)]).map { InkMark.pen(.line($0, StageStroke.Grip(weight: 6, wobble: 0.2, entry: 0.5, exit: 0.9), seed: seed), color) } : []
        return line + dashes(foot, tip, 1.4, theme.softInk.opacity(0.75), on: 3, off: 4.5) + [.fill(.disc(point(foot), 2.6), theme.softInk)]
    }

    /// The straight way that the tip of a vector has come.
    func path(from start: Place3, to end: Place3, isStrong: Bool = false) -> [InkMark] {
        let (first, last) = (point(start), point(end))
        guard hypot(last.x - first.x, last.y - first.y) >= 12 else { return [] }
        return isStrong ? dashes(start, end, 2.4, theme.ink, on: 6, off: 5.5) : dashes(start, end, 1.6, theme.softInk, on: 3, off: 5)
    }

    // MARK: - Lines and planes

    func flat(_ flat: SpaceDrawing.Flat, above: Bool, isDotted: Bool) -> [InkMark] {
        let ink = theme.lilac.ink, strength = above ? 1 : Shade.below
        switch flat {
        case let .line(end), let .axis(end):
            var start = -end
            if case .axis = flat { start *= SpaceDrawing.Flat.stub }
            guard let (from, to) = Floor.half((start, end), above: above) else { return [] }
            return (isDotted ? [dots(from, to, ink)] : stroke(from, to, Weight.line, ink, "line")).map { $0.faded(strength) }
        case let .patch(patch):
            let ring = Floor.half(patch.corners, above: above)
            guard ring.count > 2 else { return [] }
            let inside = patch.lines.compactMap { Floor.half($0, above: above) }
            let sides = zip(patch.corners, patch.corners.dropFirst() + patch.corners.prefix(1)).compactMap { Floor.half(($0, $1), above: above) }
            let edge = isDotted ? sides.map { dots($0.0, $0.1, ink) } : sides.enumerated().flatMap { stroke($1.0, $1.1, 1.5, ink, "side \($0)") }
            return (area(ring, theme.lilac.tint.opacity(isDotted ? Shade.wash * 0.5 : Shade.wash)) + (isDotted ? [] : [.fill(lines(inside), ink.opacity(Shade.line))]) + edge).map { $0.faded(strength) }
        }
    }

    /// Part of a line that stays.
    func stay(from start: Place3, to end: Place3) -> [InkMark] { stroke(start, end, Weight.line, theme.lilac.ink, "line") }

    /// At even distances from the origin outward, as on Wisp's plane.
    private func dots(_ from: Place3, _ to: Place3, _ color: InkColor) -> InkMark {
        let (first, last, path) = (point(from), point(to), CGMutablePath())
        let count = max(1, Int(hypot(last.x - first.x, last.y - first.y) / 9.5))
        for index in 0 ... count {
            let place = first.mixed(with: last, by: CGFloat(index) / CGFloat(count))
            if brush.room.reach.contains(place) { path.addPath(.disc(place, 2)) }
        }
        return .fill(path, color)
    }

    func beads(_ places: [Place3]) -> InkMark {
        let path = CGMutablePath()
        places.map(point).filter(brush.room.reach.contains).forEach { path.addPath(.disc($0, 4.2)) }
        return .fill(path, theme.lilac.ink)
    }

    // MARK: - The cube

    /// The three vectors that the axes are made of, where the matrix has taken them.
    func columns(_ map: SpaceMap, _ side: Double) -> [InkMark] {
        zip(map.columns.map { $0 * side }, [theme.coral.tint, theme.sage.ink, theme.lilac.ink]).enumerated().flatMap { arrow($1.0, $1.1, Weight.column, "column \($0)") }
    }

    /// The cube as a map has it. The sides that one can see are colored, and the edges behind them are thin.
    func cube(_ map: SpaceMap, _ side: Double, isStart: Bool) -> [InkMark] {
        let sides = map.columns.map { $0 * side }
        let isFlipped = simd_dot(simd_cross(sides[0], sides[1]), sides[2]) < 0
        // For each direction, whether one sees the side that lies away from the origin.
        let isFar = (0 ..< 3).map { index -> Bool in
            let normal = simd_cross(sides[(index + 1) % 3], sides[(index + 2) % 3])
            return (simd_dot(normal, camera.toward) > 0) != isFlipped
        }
        let faces = isStart ? [] : (0 ..< 3).flatMap { face($0, isFar[$0], sides) }
        let edges = (0 ..< 3).flatMap { edges(along: $0, sides, isFar, isStart) }
        return edges.filter(\.isHidden).flatMap(\.marks) + faces + edges.filter { !$0.isHidden }.flatMap(\.marks)
    }

    private func face(_ index: Int, _ isFar: Bool, _ sides: [Place3]) -> [InkMark] {
        let start = isFar ? sides[index] : .zero
        let (b, c) = (sides[(index + 1) % 3], sides[(index + 2) % 3])
        // The light comes from above, so the top is the brightest.
        return area([start, start + b, start + b + c, start + c], theme.apricot.tint.opacity([0.5, 0.38, 0.28][index]))
    }

    private func edges(along index: Int, _ sides: [Place3], _ isFar: [Bool], _ isStart: Bool) -> [(isHidden: Bool, marks: [InkMark])] {
        let (next, last) = ((index + 1) % 3, (index + 2) % 3)
        return [(false, false), (true, false), (false, true), (true, true)].map { atNext, atLast in
            let start = (atNext ? sides[next] : .zero) + (atLast ? sides[last] : .zero)
            // An edge is behind when both sides that meet there are.
            let isHidden = isFar[next] != atNext && isFar[last] != atLast
            if isStart { return (isHidden, isHidden ? [] : dashes(start, start + sides[index], 1.2, shade(Shade.before), on: 4, off: 4)) }
            return (isHidden, isHidden ? dashes(start, start + sides[index], 1.2, theme.apricot.ink.opacity(0.6), on: 3, off: 4)
                : stroke(start, start + sides[index], Weight.edge, theme.apricot.ink, "edge \(index)\(atNext)\(atLast)"))
        }
    }

    // MARK: - Names

    /// With bare paper around the letters, because in space something always runs behind them.
    func name(_ label: SpaceLabel, at place: Place3) -> [InkMark] {
        let color: InkColor
        switch label.tone {
        case .soft: color = theme.softInk
        case .ink: color = theme.ink
        case .line: color = theme.lilac.ink
        case let .marker(index): color = Hue.number(index, theme).ink
        }
        let middle = point(place) + label.way, words = label.words
        return [.halo(words, at: CGPoint(x: middle.x - words.size.width / 2, y: middle.y - words.size.height / 2), 2.5, theme.paper), words.mark(at: middle, color)]
    }
}
