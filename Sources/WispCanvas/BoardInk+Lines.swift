import CoreGraphics

/// The lines of a board.
extension BoardInk {
    /// Half of the gap in a line where another one crosses it, and how far it runs straight from there on both sides.
    private static let gapAtCrossing: CGFloat = 5.5
    private static let straightAtGap: CGFloat = 12
    private static let dash: CGFloat = 5
    private static let airAtHalo: CGFloat = 1.8
    /// From the border of a node to a line that leaves it, so that its round end lies on the outline and not inside.
    private static let airAtStart: CGFloat = 1.1
    /// The same for the tip of an arrow.
    private static let airAtEnd: CGFloat = 2.2

    var lines: [InkElement] {
        let routes = routes
        return zip(zip(board.edges, routes), cuts(in: routes)).compactMap { line, cuts in element(for: line.0, route: line.1, cuts: cuts) }
    }

    /// The way of every line, in the order of the edges.
    var routes: [[CGPoint]] { board.edges.map { isOnAxis($0) ? [] : route(of: $0) } }

    /// Where each line has a gap, so that another one can pass.
    func cuts(in routes: [[CGPoint]]) -> [[CGFloat]] {
        let gaps = routes.indices.flatMap { first in
            routes.indices.dropFirst(first + 1).flatMap { gaps(between: first, and: $0, in: routes) }
        }
        return routes.indices.map { line in gaps.filter { $0.line == line }.map(\.place).sorted() }
    }

    /// Of two lines that cross, the one that runs straight for longer has the gap, because the eye finds its other half. Right at
    /// a bend a line would seem to end, so where both of them bend neither has one.
    private func gaps(between first: Int, and second: Int, in routes: [[CGPoint]]) -> [(line: Int, place: CGFloat)] {
        let least = (Self.gapAtCrossing + Self.straightAtGap) * board.scale
        return routes[first].crossings(with: routes[second]).compactMap { crossing in
            let (here, there) = (routes[first].straightReach(around: crossing.here), routes[second].straightReach(around: crossing.there))
            guard max(here, there) >= least else { return nil }
            return there > here + 1 ? (second, crossing.there) : (first, crossing.here)
        }
    }

    /// Lines between neighbors on a timeline are the axis itself, so only their label is drawn.
    private func isOnAxis(_ edge: LaidOutBoard.Edge) -> Bool { board.kind == .timeline && edge.curve.segments.count == 1 }

    /// From border to border, or to the edge of a highlight, so that a line never runs over one.
    private func route(of edge: LaidOutBoard.Edge) -> [CGPoint] {
        let line = edge.curve.evenPoints(spacing: 3).trimmed(start: Self.airAtStart * board.scale, end: Self.airAtEnd * board.scale)
        return outsideHalo(of: edge.to, Array(outsideHalo(of: edge.from, line.reversed()).reversed()))
    }

    /// The line without its last stretch where that is inside the highlight.
    func outsideHalo(of id: String, _ line: [CGPoint]) -> [CGPoint] {
        guard let halo = halo(of: id, air: Self.airAtHalo) else { return line }
        let kept = line.count - line.reversed().prefix { halo.contains($0) }.count
        return kept > 3 ? Array(line.prefix(kept)) : line
    }

    private func element(for edge: LaidOutBoard.Edge, route: [CGPoint], cuts: [CGFloat]) -> InkElement? {
        let label = edge.label.map {
            InkElement.Part.label($0, .node(.note), scale: board.scale, color: theme.coral.ink, isCentered: true)
        }
        let frame = edge.label?.frame ?? CGRect(origin: edge.curve.start, size: .zero)
        let strokes = route.isEmpty ? [] : edge.isExpected ? dashes(along: route) : shaft(edge, route, cuts: cuts)
        let parts = strokes + (label.map { [$0] } ?? [])
        return parts.isEmpty ? nil : InkElement(key: edge.isExpected ? .guess(edge.id) : .edge(edge.id), frame: frame, isLine: true, parts: parts)
    }

    /// The line, with a small gap wherever another one passes, so that each can be followed through.
    private func shaft(_ edge: LaidOutBoard.Edge, _ route: [CGPoint], cuts: [CGFloat]) -> [InkElement.Part] {
        let length = route.length
        let gap = Self.gapAtCrossing * board.scale
        let ends = zip([0] + cuts.map { $0 + gap }, cuts.map { $0 - gap } + [length]).filter { $1 - $0 > gap }
        // A ring has to look round, and a hand that strays much gives it flat spots.
        let wobble: CGFloat = board.kind == .cycle ? 0.25 : 0.7
        return ends.enumerated().map { index, piece in
            let part = cuts.isEmpty ? route : route.part(from: piece.0, to: piece.1)
            let (isFirst, isLast) = (index == 0, index == ends.count - 1)
            return .pen(
                .line(part, pen: pen(2.1, wobble: wobble, entry: isFirst ? 0.85 : 0.7, exit: isLast ? 1.05 : 0.7), seed: inkSeed(edge.from + ">" + edge.to)),
                color(of: edge), during: 0.85 * piece.0 / max(length, 1) ... 0.85 * piece.1 / max(length, 1)
            )
        }
    }

    /// A light dotted line to a node whose own line has not arrived.
    private func dashes(along route: [CGPoint]) -> [InkElement.Part] {
        let (dash, length) = (Self.dash * board.scale, route.length)
        return stride(from: dash, to: length - dash, by: dash * 2.1).map { start in
            .pen(.line(route.part(from: start, to: start + dash), pen: pen(1.7, wobble: 0, entry: 0.8, exit: 0.8, taper: 3), seed: 1), theme.softInk)
        }
    }

    func arrowhead(_ edge: LaidOutBoard.Edge) -> InkElement? {
        guard !isOnAxis(edge), !edge.isExpected else { return nil }
        let route = route(of: edge)
        guard let tip = route.last else { return nil }
        // The way the last stretch runs, which is where the line really comes from when it bends right before its end.
        let back = route.reversed().first { $0.distance(to: tip) > 5 * board.scale } ?? edge.curve.start
        let direction = CGVector(dx: tip.x - back.x, dy: tip.y - back.y)
        let head = arrowhead(at: tip, along: direction, length: 11 * board.scale, weight: 2.3)
        return InkElement(
            key: .head(edge.id), frame: CGRect(origin: tip, size: .zero), isLine: true,
            parts: head.map { .pen($0, color(of: edge), during: 0.65 ... 1) }
        )
    }

    /// The line that closes a loop gets the second pen, since it runs against the rest of the flow.
    private func color(of edge: LaidOutBoard.Edge) -> InkColor {
        board.kind == .flow && closesLoop(edge) ? theme.coral.ink : theme.ink
    }

    private func closesLoop(_ edge: LaidOutBoard.Edge) -> Bool {
        guard edge.from != edge.to else { return true }
        guard let from = board.nodes.firstIndex(where: { $0.id == edge.from }), let to = board.nodes.firstIndex(where: { $0.id == edge.to }),
              to < from else { return false }
        var (seen, open) = (Set([edge.to]), [edge.to])
        while let node = open.popLast() {
            if node == edge.from { return true }
            open += board.edges.filter { $0.from == node && seen.insert($0.to).inserted }.map(\.to)
        }
        return false
    }

    /// Two short strokes that meet at the tip.
    func arrowhead(at tip: CGPoint, along direction: CGVector, length: CGFloat, weight: CGFloat) -> [InkStroke] {
        [-1, 1].map { side in
            let angle = atan2(direction.dy, direction.dx) + .pi + CGFloat(side) * 0.47
            let end = CGPoint(x: tip.x + cos(angle) * length, y: tip.y + sin(angle) * length)
            return InkStroke.line([tip, end], pen: pen(weight, wobble: 0, exit: 0.6, taper: 6), seed: 1)
        }
    }
}
