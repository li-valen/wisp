import CoreGraphics

/// Nodes and lines that come when a board can be seen already. Wisp's own: the layout would make the best of the room and move what is there.
extension LaidOutBoard {
    private enum Late {
        static let gap: CGFloat = 40
        /// Between a line that goes around a node and that node.
        static let air: CGFloat = 16
        static let corner: CGFloat = 12
        static let labelGap: CGFloat = 5
        /// A row gets no longer than this because something new goes to its end.
        static let row: CGFloat = 780
    }

    /// The same board with what is new under it, and with new lines around what is there. Nil when there is no room for that, or when a node says something
    /// else now, or for a kind of board whose things all stand by each other's size.
    func continued(with board: Board, upTo size: CGSize) -> LaidOutBoard? {
        guard kind == .flow || kind == .tree, board.columns.isEmpty, board.bars.isEmpty, board.dots.isEmpty else { return nil }
        let texts = Dictionary(board.nodes.map { ($0.id, $0.text) }, uniquingKeysWith: { first, _ in first }), known = Set(nodes.map(\.id))
        guard nodes.allSatisfy({ texts[$0.id] == $0.text }), let block = block(of: board.nodes.filter { !known.contains($0.id) }, on: board, upTo: size) else { return nil }
        let nodes = self.nodes + block.nodes, there = edges.filter { !$0.isExpected } + block.edges, drawn = Set(there.map(\.id))
        let late = board.drawableEdges.filter { !drawn.contains($0.id) && $0.from != $0.to }.compactMap { edge($0, among: nodes) }
        let drawing = Drawing(nodes: nodes, edges: there + late, groups: groups + block.groups)
        let margin = Page.margin(for: self.size)
        let sheet = CGSize(width: max(self.size.width, drawing.bounds.maxX + margin).rounded(.up), height: max(self.size.height, drawing.bounds.maxY + margin).rounded(.up))
        guard sheet.width <= size.width, sheet.height <= size.height, drawing.bounds.minX >= 2, drawing.bounds.minY >= (title?.frame.maxY ?? 0) else { return nil }
        return LaidOutBoard(kind: kind, size: sheet, scale: scale, title: title, drawing: drawing, focusedID: board.focusedID)
    }

    /// The new nodes with the lines among them, laid out on their own and put to the right of everything else, as high as the node they come from, or under
    /// it where the row is full.
    private func block(of new: [Board.Node], on board: Board, upTo size: CGSize) -> Drawing? {
        guard !new.isEmpty else { return Drawing() }
        let ids = Set(new.map(\.id))
        let part = Board(kind: kind, nodes: new, edges: board.edges.filter { ids.isSuperset(of: [$0.from, $0.to]) }, groups: board.groups.filter { group in ids.isSuperset(of: group.members) })
        let laid = BoardLayout.layout(part, preferring: CGSize(width: max(self.size.width, 560), height: size.height), upTo: size).finished()
        guard laid.isReadable else { return nil }
        let (here, block, link) = (contentBounds, laid.contentBounds, board.edges.first { !ids.contains($0.from) && ids.contains($0.to) })
        var corner = CGPoint(x: here.minX, y: here.maxY + Late.gap)
        if here.maxX + Late.gap + block.width + Page.margin(for: self.size) <= min(max(self.size.width, Late.row), size.width) {
            let from = nodes.first { $0.id == link?.from }?.frame, to = laid.nodes.first { $0.id == link?.to }?.frame
            corner = CGPoint(x: here.maxX + Late.gap, y: max(here.minY, (from?.midY ?? here.midY) - (to?.midY ?? block.midY) + block.minY))
        }
        return Drawing(nodes: laid.nodes, edges: laid.edges, groups: laid.groups).placed(by: Placement(scale: 1, x: corner.x - block.minX, y: corner.y - block.minY))
    }

    private func edge(_ edge: Board.Edge, among nodes: [Node]) -> Edge? {
        guard let from = nodes.first(where: { $0.id == edge.from }), let to = nodes.first(where: { $0.id == edge.to }),
              let route = LateRoute(around: nodes.map(\.frame), air: Late.air).way(from: from.frame, to: to.frame) else { return nil }
        let curve = EdgeCurve.rounded(through: route, corner: Late.corner)
        guard !edge.label.isEmpty else { return Edge(id: edge.id, curve: curve, label: nil) }
        let words = InkTextSizes.shared.size(of: edge.label, in: .node(.note), width: 160), text = CGSize(width: words.width * scale, height: words.height * scale)
        let (across, up) = (text.width / 2 + Late.labelGap, text.height / 2 + Late.labelGap), top = title?.frame.maxY ?? 0
        // On the side where nothing is, beside the longest piece of the line that has such a side.
        let pieces = zip(route, route.dropFirst()).sorted { $0.0.distance(to: $0.1) > $1.0.distance(to: $1.1) }
        let places = pieces.flatMap { start, end -> [CGRect] in
            let ways = abs(start.y - end.y) < 1 ? [CGPoint(x: 0, y: -up), CGPoint(x: 0, y: up)] : [CGPoint(x: across, y: 0), CGPoint(x: -across, y: 0)]
            return ways.map { CGRect(center: CGPoint(x: (start.x + end.x) / 2 + $0.x, y: (start.y + end.y) / 2 + $0.y), size: text) }
        }.filter { $0.minX >= 2 && $0.minY >= top }
        guard let place = places.first(where: { place in !nodes.contains { $0.frame.intersects(place) } }) ?? places.first else { return Edge(id: edge.id, curve: curve, label: nil) }
        return Edge(id: edge.id, curve: curve, label: Label(text: edge.label, frame: place))
    }
}

/// The shortest way between two frames that keeps off all others, with straight pieces and few turns.
struct LateRoute {
    private struct Step: Hashable { let x: Int, y: Int, isLevel: Bool }
    /// What a turn costs, in points.
    private static let turn: CGFloat = 60

    let frames: [CGRect]
    private let xs: [CGFloat], ys: [CGFloat]

    /// Lines run beside the frames, at their middles, and nowhere else.
    init(around frames: [CGRect], air: CGFloat) {
        self.frames = frames
        xs = Set(frames.flatMap { [$0.minX - air, $0.midX, $0.maxX + air] }).sorted()
        ys = Set(frames.flatMap { [$0.minY - air, $0.midY, $0.maxY + air] }).sorted()
    }

    /// From the border of one to the border of the other. Nil when there is none.
    func way(from start: CGRect, to end: CGRect) -> [CGPoint]? {
        guard let x = xs.firstIndex(of: start.midX), let y = ys.firstIndex(of: start.midY), let endX = xs.firstIndex(of: end.midX), let endY = ys.firstIndex(of: end.midY) else { return nil }
        let first = [true, false].map { Step(x: x, y: y, isLevel: $0) }
        var costs = Dictionary(uniqueKeysWithValues: first.map { ($0, CGFloat(0)) }), before: [Step: Step] = [:], open = Set(first)
        while let here = open.min(by: { costs[$0, default: 0] < costs[$1, default: 0] }) {
            if here.x == endX, here.y == endY { return outside(trail(to: here, before), start, end) }
            open.remove(here)
            for (next, cost) in neighbors(of: here, start, end) where costs[here, default: 0] + cost < costs[next, default: .infinity] {
                (costs[next], before[next]) = (costs[here, default: 0] + cost, here)
                open.insert(next)
            }
        }
        return nil
    }

    private func place(_ step: Step) -> CGPoint { CGPoint(x: xs[step.x], y: ys[step.y]) }

    private func neighbors(of here: Step, _ start: CGRect, _ end: CGRect) -> [(Step, CGFloat)] {
        let ahead = [-1, 1].map { Step(x: here.x + (here.isLevel ? $0 : 0), y: here.y + (here.isLevel ? 0 : $0), isLevel: here.isLevel) }
        let steps = ahead.filter { xs.indices.contains($0.x) && ys.indices.contains($0.y) }.compactMap { next -> (Step, CGFloat)? in
            let (from, to) = (place(here), place(next)), piece = CGRect(origin: from, size: .zero).including(to).insetBy(dx: -1, dy: -1)
            return frames.contains { $0 != start && $0 != end && $0.intersects(piece) } ? nil : (next, from.distance(to: to))
        }
        return steps + [(Step(x: here.x, y: here.y, isLevel: !here.isLevel), Self.turn)]
    }

    private func trail(to last: Step, _ before: [Step: Step]) -> [CGPoint] {
        var (route, step) = ([place(last)], last)
        while let earlier = before[step] {
            step = earlier
            if place(step) != route[0] { route = [place(step)] + route }  // a turn stays where it is
        }
        return route.enumerated().filter { index, place in
            guard index > 0, index < route.count - 1 else { return true }
            let (a, b) = (route[index - 1], route[index + 1])
            return !(a.x == place.x && place.x == b.x || a.y == place.y && place.y == b.y)
        }.map(\.element)
    }

    /// Without the parts inside of the two frames.
    private func outside(_ route: [CGPoint], _ start: CGRect, _ end: CGRect) -> [CGPoint]? {
        guard let from = Self.leaving(start, along: route), let to = Self.leaving(end, along: Array(route.reversed())) else { return nil }
        let inner = route.dropFirst(from.index).dropLast(to.index)
        return [from.place] + inner + [to.place]
    }

    /// Where a route that starts in a frame leaves it, and how many of its places are inside.
    private static func leaving(_ frame: CGRect, along route: [CGPoint]) -> (place: CGPoint, index: Int)? {
        guard let index = route.firstIndex(where: { !frame.insetBy(dx: -0.5, dy: -0.5).contains($0) }), index > 0 else { return nil }
        let (inside, outside) = (route[index - 1], route[index])
        return (CGPoint(x: min(max(outside.x, frame.minX), frame.maxX), y: inside.y == outside.y ? inside.y : min(max(outside.y, frame.minY), frame.maxY)), index)
    }
}
