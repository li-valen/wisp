import CoreGraphics
import WispCanvas

/// Draws every form in the simplest way that is right. It stands in for whatever the other painters leave out, and lets the player
/// and the films be made before those are done.
public struct PlainPainter: StagePainter {
    private static let samples = 240
    private static let dotRadius: CGFloat = 5
    private static let headLength: CGFloat = 13
    private static let cells = 60

    public init() {}

    public func ground(_ frame: StageFrame, _ brush: Brush) -> [InkMark]? {
        guard brush.room.kind != .sketch else { return [] }
        let room = brush.room
        let grid = room.kind == .grid ? gridLines(room).map { InkMark.pen(.line($0, .thin, seed: "grid"), brush.theme.hairline).faded(0.55) } : []
        let axes = (room.y.contains(0) ? [[Spot(room.x.lowerBound, 0), Spot(room.x.upperBound, 0)]] : [])
            + (room.x.contains(0) ? [[Spot(0, room.y.lowerBound), Spot(0, room.y.upperBound)]] : [])
        return grid + axes.map { .pen(.line(room.points($0), StageStroke.Grip(weight: 1.6, wobble: 0.5), seed: "axis"), brush.theme.softInk) }
    }

    private func gridLines(_ room: StageRoom) -> [[CGPoint]] {
        func whole(_ range: ClosedRange<Double>) -> [Double] {
            guard range.upperBound - range.lowerBound < Double(Self.cells) else { return [] }
            return Array(stride(from: range.lowerBound.rounded(.up), through: range.upperBound, by: 1))
        }
        return whole(room.x).map { room.points([Spot($0, room.y.lowerBound), Spot($0, room.y.upperBound)]) }
            + whole(room.y).map { room.points([Spot(room.x.lowerBound, $0), Spot(room.x.upperBound, $0)]) }
    }

    public func marks(_ figure: Figure, _ brush: Brush) -> [InkMark]? {
        let room = brush.room
        switch figure.form {
        case .number, .text, .contour, .field: return []
        case let .dot(spot): return !room.reach.contains(room.point(spot)) ? [] : [.fill(disc(room.point(spot), Self.dotRadius), figure.tint == .ink ? brush.theme.ink : brush.marker(figure.tint).tint)]
        case let .arrow(from, to): return arrow(room.point(from), room.point(to), figure, brush)
        case let .line(spots): return open(spots, figure, brush)
        case let .path(spots): return open(Outline.smooth(spots, isClosed: false), figure, brush)
        case let .outline(spots, false): return open(spots, figure, brush)
        case let .polygon(spots), let .outline(spots, true): return closed(room.points(spots), figure, brush)
        case let .blob(spots): return closed(room.points(Outline.smooth(spots, isClosed: true)), figure, brush)
        case .oval: return closed(room.points(Outline.ring(figure.form)), figure, brush)
        case let .angle(first, corner, last): return brush.line(arc(room.point(first), room.point(corner), room.point(last)), figure, .line)
        case let .graph(graph): return pieces(graph, room).flatMap { brush.line($0, figure) }
        case let .trail(trail): return open(trail.spots(at: steps(trail.from, trail.to)).filter(\.isFinite), figure, brush)
        case let .area(top, bottom): return area(top, bottom, figure, brush)
        case let .bars(bars): return bars.flatMap { closed(room.points([Spot($0.from, 0), Spot($0.from, $0.height), Spot($0.to, $0.height), Spot($0.to, 0)]), figure, brush) }
        case let .grid(map): return movedGrid(map, figure, brush)
        case let .span(along): return span(along, figure, brush)
        case let .stamp(_, spot, size, _):
            return closed(room.points([Spot(-1, -1), Spot(1, -1), Spot(1, 1), Spot(-1, 1)].map { spot + $0 * size / 2 }), figure, brush)
        }
    }

    // MARK: - Pieces

    private func disc(_ center: CGPoint, _ radius: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2), transform: nil)
    }

    private func arrow(_ from: CGPoint, _ to: CGPoint, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let length = hypot(to.x - from.x, to.y - from.y)
        guard length > 1 else { return [.fill(disc(to, 3), brush.ink(figure))] }
        let isSeen = brush.room.reach.contains(to)
        let head = figure.reach > 0.9 && isSeen ? StageStroke.head(at: to, from: from, length: min(Self.headLength, length * 0.45)) : []
        return brush.room.visible([from, to]).flatMap { brush.line($0, figure) } + head.map { .pen($0, brush.ink(figure)) }
    }

    private func open(_ spots: [Spot], _ figure: Figure, _ brush: Brush) -> [InkMark] {
        brush.room.visible(brush.room.points(spots)).flatMap { brush.line($0, figure) }
    }

    private func closed(_ ring: [CGPoint], _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let inside = brush.room.visible(ring: ring)
        guard inside.count > 2 else { return [] }
        let path = CGMutablePath()
        path.addLines(between: inside)
        path.closeSubpath()
        let wash = InkMark.fill(path, brush.wash(figure)).faded(figure.reach)
        let isWhole = ring.allSatisfy(brush.room.reach.contains)
        guard isWhole, !figure.isDashed else { return [wash] + brush.room.visible(ring + ring.prefix(1)).flatMap { brush.line($0, figure) } }
        return [wash, .pen(.loop(ring, seed: figure.id), brush.ink(figure), upTo: figure.reach)]
    }

    private func arc(_ first: CGPoint, _ corner: CGPoint, _ last: CGPoint) -> [CGPoint] {
        let start = atan2(first.y - corner.y, first.x - corner.x)
        let turn = remainder(atan2(last.y - corner.y, last.x - corner.x) - start, 2 * .pi)
        let radius = min(26, 0.6 * min(hypot(first.x - corner.x, first.y - corner.y), hypot(last.x - corner.x, last.y - corner.y)))
        return (0 ... 20).map { CGPoint(x: corner.x + radius * cos(start + turn * CGFloat($0) / 20), y: corner.y + radius * sin(start + turn * CGFloat($0) / 20)) }
    }

    private func steps(_ from: Double, _ to: Double) -> [Double] { (0 ... Self.samples).map { from + (to - from) * Double($0) / Double(Self.samples) } }

    /// The curve where it is on the paper, cut where it has no value.
    private func pieces(_ graph: Graph, _ room: StageRoom) -> [[CGPoint]] {
        let places = steps(graph.from ?? room.x.lowerBound, graph.to ?? room.x.upperBound)
        let spots = zip(places, graph.heights(at: places)).map { graph.placement(Spot($0, $1)) }
        return spots.split { !$0.isFinite }.flatMap { room.visible(room.points(Array($0))) }
    }

    private func area(_ top: Graph, _ bottom: Graph?, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let places = steps(top.from ?? 0, top.to ?? 0)
        func edge(_ graph: Graph) -> [Spot] { zip(places, graph.heights(at: places)).map { Spot($0, $1) }.filter(\.isFinite) }
        let floor = bottom.map(edge) ?? [Spot(places[0], 0), Spot(places[places.count - 1], 0)]
        let path = CGMutablePath()
        path.addLines(between: brush.room.visible(ring: brush.room.points(edge(top) + floor.reversed())))
        path.closeSubpath()
        return [.fill(path, brush.wash(figure))]
    }

    /// The grid as the map leaves it.
    private func movedGrid(_ map: LinearMap, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let reach = Double(12)
        let path = CGMutablePath()
        for (line, offset) in zip(Self.gridHand, stride(from: -reach, through: reach, by: 1)) {
            for ends in [(Spot(offset, -reach), Spot(offset, reach)), (Spot(-reach, offset), Spot(reach, offset))] {
                line.add(to: path, from: brush.room.point(map(ends.0)), to: brush.room.point(map(ends.1)), within: brush.room.reach)
            }
        }
        return [.fill(path, brush.theme.paper.mixed(with: brush.theme.ink, by: 0.37))]
    }

    /// One line of the moved grid for each step from the origin, drawn once.
    private static let gridHand = (0 ... 24).map { InkLine(length: 1200, sight: 640, weight: 1.15, seed: "moved grid \($0)") }

    private func span(_ along: Spot, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        guard along.length > 1e-9 else { return [.fill(disc(brush.room.point(.origin), Self.dotRadius), brush.ink(figure))] }
        let room = brush.room
        let far = Spot(max(abs(room.x.lowerBound), abs(room.x.upperBound)), max(abs(room.y.lowerBound), abs(room.y.upperBound))).length
        let way = along / along.length * far
        return room.visible(room.points([way * -1, way])).flatMap { brush.line($0, figure) }.map { $0.faded(0.8) }
    }
}
