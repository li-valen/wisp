import CoreGraphics
import WispCanvas
import WispVisuals

/// Vectors, and the lines that they span.
enum VectorInk {
    private enum Metrics {
        static let weight: CGFloat = 2.8
        static let head: CGFloat = 13
        /// A short arrow has a head of this part of its length.
        static let headShare: CGFloat = 0.45
        /// What a vector leaves that a matrix has taken to zero.
        static let ring: CGFloat = 5.5
        static let span: CGFloat = 2.3
        static let bead: CGFloat = 2.7
        /// Beads closer together than this are left out.
        static let beadGap: CGFloat = 16
        static let mostBeads = 24
        /// A line whose vector has shrunk to this part of what it was starts to shrink itself, or it would be gone all at once.
        static let shrinking = 0.05
        static let nameSpots = [0.86, 0.7, 0.5]
        /// The stroke across a longer arrow where its tip was before.
        static let mark: CGFloat = 7.5
    }

    private static let grip = StageStroke.Grip(weight: Metrics.weight, wobble: 0.4, entry: 0.8, exit: 1)
    private static let spanGrip = StageStroke.Grip(weight: Metrics.span, wobble: 0.5, entry: 1, exit: 1)

    // MARK: - Arrows

    /// While the pen draws it, the head goes along at its tip.
    static func arrow(_ from: Spot, _ to: Spot, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let (start, end) = (brush.room.point(from), brush.room.point(from.mixed(with: to, by: figure.reach)))
        guard figure.reach > 0.001 else { return [] }
        let length = hypot(end.x - start.x, end.y - start.y)
        let ink = brush.arrowInk(figure)
        guard length > 1 else { return brush.room.reach.contains(end) ? [zero(at: end, ink)] : [] }
        // Where it is dotted, the last dash would end anywhere under the head.
        let line = figure.isDashed
            ? StageStroke.dashes([start, end], grip, on: 8, off: 6, seed: figure.id).filter { brush.room.reach.contains($0.course.first ?? .zero) }
            : brush.room.visible([start, end]).map { StageStroke.line($0, grip, seed: figure.id) }
        guard brush.room.reach.contains(end) else { return line.map { .pen($0, ink) } }
        let back = CGPoint(x: end.x + (start.x - end.x) / length, y: end.y + (start.y - end.y) / length)
        return (line + StageStroke.head(at: end, from: back, length: min(Metrics.head, length * Metrics.headShare), headGrip)).map { .pen($0, ink) } + oldTip(figure, brush)
    }

    /// Where the arrow ended before a matrix made it longer.
    private static func oldTip(_ figure: Figure, _ brush: Brush) -> [InkMark] {
        guard figure.hasGrown, case let .arrow(start, old)? = figure.before else { return [] }
        let (from, tip) = (brush.room.point(start), brush.room.point(old))
        let length = max(hypot(tip.x - from.x, tip.y - from.y), 0.001)
        let across = CGVector(dx: (tip.y - from.y) / length * Metrics.mark, dy: (from.x - tip.x) / length * Metrics.mark)
        guard brush.room.reach.contains(tip) else { return [] }
        let ends = [CGPoint(x: tip.x - across.dx, y: tip.y - across.dy), CGPoint(x: tip.x + across.dx, y: tip.y + across.dy)]
        return [.pen(.line(ends, StageStroke.Grip(weight: 2.4, wobble: 0), seed: figure.id), brush.ink(figure))]
    }

    static let headGrip = StageStroke.Grip(weight: 2.5, wobble: 0, exit: 0.65, taper: 6)

    /// A small ring around the origin: something was here, and it is nothing now.
    private static func zero(at place: CGPoint, _ ink: InkColor) -> InkMark {
        let ring = CGMutablePath()
        ring.addPath(.disc(place, Metrics.ring))
        return .fill(ring.copy(strokingWithWidth: 2.2, lineCap: .round, lineJoin: .round, miterLimit: 1), ink)
    }

    // MARK: - Spans

    /// The whole line, with a bead at every multiple of its vector, so that it is seen to be made of them.
    static func span(_ along: Spot, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let (room, ink) = (brush.room, brush.ink(figure))
        let origin = room.point(.origin)
        guard let ends = ends(of: along, room) else { return room.reach.contains(origin) ? [zero(at: origin, ink)] : [] }
        let share = share(of: along, figure)
        let route = ends.map { CGPoint(x: origin.x + ($0.x - origin.x) * share, y: origin.y + ($0.y - origin.y) * share) }
        let visible = room.visible(route)
        let line = visible.flatMap { part -> [InkMark] in
            figure.isDashed ? brush.line(part, figure, spanGrip) : [.pen(.line(part, spanGrip, seed: figure.id), ink, upTo: figure.reach)]
        }
        return line + beads(along, share, figure, brush)
    }

    private static func beads(_ along: Spot, _ share: Double, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let room = brush.room
        let (origin, first) = (room.point(.origin), room.point(along))
        let gap = hypot(first.x - origin.x, first.y - origin.y)
        let strength = Ease.ramp(gap, Metrics.beadGap * 0.6, Metrics.beadGap) * Ease.ramp(figure.reach, 0.8, 1)
        guard strength > 0 else { return [] }
        let path = CGMutablePath()
        for number in -Metrics.mostBeads ... Metrics.mostBeads where number != 0 {
            let place = room.point(along * Double(number))
            if room.area.contains(place) { path.addPath(.disc(place, Metrics.bead)) }
        }
        return path.isEmpty ? [] : [.fill(path, brush.ink(figure)).faded(strength)]
    }

    /// Where the line leaves the paper on both sides. Nil for a vector that is zero.
    private static func ends(of along: Spot, _ room: StageRoom) -> [CGPoint]? {
        guard along.length > 1e-9 else { return nil }
        let way = Spot(along.x * room.scale.width, along.y * room.scale.height)
        let far = Double(hypot(room.reach.width, room.reach.height)) + room.point(.origin).away(from: room.reach)
        let unit = way / way.length * far
        let origin = room.point(.origin)
        return [CGPoint(x: origin.x - unit.x, y: origin.y + unit.y), CGPoint(x: origin.x + unit.x, y: origin.y - unit.y)]
    }

    private static func share(of along: Spot, _ figure: Figure) -> Double {
        guard case let .span(start)? = figure.before, start.length > 0 else { return 1 }
        return Ease.smooth(along.length / start.length / Metrics.shrinking)
    }

    /// On the paper whatever the line does, first on the side that points up.
    static func nameSpots(_ along: Spot, before: StageForm?, in room: StageRoom) -> [Spot] {
        // What a matrix takes to zero is still named where it was.
        if along.length <= 1e-9, case let .span(start)? = before { return nameSpots(start, before: nil, in: room) }
        guard let ends = ends(of: along, room) else { return [.origin] }
        let box = room.area.insetBy(dx: 1, dy: 1)
        guard let part = room.visible(ends).first, let first = part.first, let last = part.last else { return [.origin] }
        let (low, high) = first.y > last.y ? (first, last) : (last, first)
        return (Metrics.nameSpots + Metrics.nameSpots.map { 1 - $0 }).map { place in
            let point = CGPoint(x: low.x + (high.x - low.x) * place, y: low.y + (high.y - low.y) * place)
            return room.spot(CGPoint(x: min(max(point.x, box.minX), box.maxX), y: min(max(point.y, box.minY), box.maxY)))
        }
    }
}

private extension CGPoint {
    func away(from box: CGRect) -> Double { Double(hypot(max(box.minX - x, 0, x - box.maxX), max(box.minY - y, 0, y - box.maxY))) }
}
