import CoreGraphics

/// Places the items of each layer across the flow: parents over the middle of their children, chains straight, and long
/// lines with as few bends as the nodes allow. Items always keep their order and their distance, so nothing overlaps.
struct CrossPositions {
    private static let rounds = 5
    private static let straightenings = 3
    /// Lines give way to nodes. Heavier ones would push nodes out of line by a visible bit.
    private static let lineWeight: CGFloat = 0.0002
    private static let looseWeight: CGFloat = 0.01

    let graph: LayerGraph
    let order: [[Int]]
    /// The separation from each item to the next one in its layer.
    private let gaps: [[CGFloat]]
    private let upAnchors: [[Int]]
    private let downAnchors: [[Int]]

    init(graph: LayerGraph, order: [[Int]]) {
        self.graph = graph
        self.order = order
        gaps = order.map { layer in zip(layer, layer.dropFirst()).map { graph.separation($0, $1) } }
        (upAnchors, downAnchors) = Self.anchors(graph)
    }

    func solved() -> [CGFloat] {
        var places = packed()
        var best = places
        var lowest = CGFloat.infinity
        for _ in 0 ..< Self.rounds {
            places = swept(swept(places, isDownward: true), isDownward: false)
            let length = length(places)
            guard length < lowest - 0.5 else { break }
            (best, lowest) = (places, length)
        }
        return (0 ..< Self.straightenings).reduce(best) { places, _ in straightened(places) }
    }

    /// What each item lines up with before and after it. A node looks at the nodes one layer away, through their
    /// labels, and at a long line only when it has nothing else.
    private static func anchors(_ graph: LayerGraph) -> (up: [[Int]], down: [[Int]]) {
        var up = [[Int]](repeating: [], count: graph.items.count)
        var down = up
        for chain in graph.chains where !chain.contains(where: { graph.items[$0].role == .bend }) {
            down[chain[0]].append(chain[chain.count - 1])
            up[chain[chain.count - 1]].append(chain[0])
        }
        let isNode = graph.items.map { $0.role == .node }
        return (
            graph.items.indices.map { isNode[$0] && !up[$0].isEmpty ? up[$0] : graph.up[$0] },
            graph.items.indices.map { isNode[$0] && !down[$0].isEmpty ? down[$0] : graph.down[$0] }
        )
    }

    private func packed() -> [CGFloat] {
        zip(order, gaps).reduce(into: [CGFloat](repeating: 0, count: graph.items.count)) { places, row in
            let (layer, gaps) = row
            var place = -gaps.reduce(0, +) / 2
            for (index, item) in layer.enumerated() {
                places[item] = place
                place += index < gaps.count ? gaps[index] : 0
            }
        }
    }

    private func length(_ places: [CGFloat]) -> CGFloat {
        graph.chains.reduce(0) { sum, chain in sum + abs(places[chain[0]] - places[chain[chain.count - 1]]) }
    }

    /// Moves each layer as near to its anchors as the distances allow.
    private func swept(_ start: [CGFloat], isDownward: Bool) -> [CGFloat] {
        let anchors = isDownward ? upAnchors : downAnchors
        let layers = Array(order.indices)
        return (isDownward ? layers : layers.reversed()).reduce(into: start) { places, layer in
            let items = order[layer]
            let goals = items.map { item -> Goal in
                let around = anchors[item]
                guard !around.isEmpty else { return Goal(place: places[item], weight: Self.looseWeight * weight(of: item)) }
                return Goal(place: Self.middle(around.map { places[$0] }), weight: weight(of: item))
            }
            for (item, place) in zip(items, Goal.nearest(goals, gaps: gaps[layer])) { places[item] = place }
        }
    }

    /// The median, which puts a parent of three right above the second.
    private static func middle(_ values: [CGFloat]) -> CGFloat {
        let sorted = values.sorted()
        return (sorted[(sorted.count - 1) / 2] + sorted[sorted.count / 2]) / 2
    }

    private func weight(of item: Int) -> CGFloat {
        switch graph.items[item].role {
        case .node, .label: return 1
        case .bend, .spacer: return Self.lineWeight
        }
    }
}

/// Where an item would like to be, and how much that matters.
struct Goal {
    let place: CGFloat
    let weight: CGFloat

    /// The places nearest to the goals, by weighted squares, that keep the order and the gaps. Exact, in one pass:
    /// items that would collide merge into a block, which settles at the mean of its goals.
    static func nearest(_ goals: [Goal], gaps: [CGFloat]) -> [CGFloat] {
        var offsets: [CGFloat] = [0]
        for gap in gaps { offsets.append(offsets[offsets.count - 1] + gap) }
        var blocks: [(sum: CGFloat, weight: CGFloat, count: Int)] = []
        for (goal, offset) in zip(goals, offsets) {
            var block = (sum: (goal.place - offset) * goal.weight, weight: goal.weight, count: 1)
            while let last = blocks.last, last.sum / last.weight > block.sum / block.weight {
                block = (last.sum + block.sum, last.weight + block.weight, last.count + block.count)
                blocks.removeLast()
            }
            blocks.append(block)
        }
        let starts = blocks.flatMap { [CGFloat](repeating: $0.sum / $0.weight, count: $0.count) }
        return zip(starts, offsets).map(+)
    }
}

// MARK: - Long lines

private extension CrossPositions {
    /// Gives each long line the straightest way through the lanes that its neighbors leave free.
    func straightened(_ start: [CGFloat]) -> [CGFloat] {
        let slots = order.enumerated().reduce(into: [(layer: Int, index: Int)](repeating: (0, 0), count: graph.items.count)) { slots, row in
            for (index, item) in row.element.enumerated() { slots[item] = (row.offset, index) }
        }
        return graph.chains.reduce(into: start) { places, chain in
            guard chain.count > 2 else { return }
            let inner = chain.dropFirst().dropLast()
            let limits = inner.map { item -> (low: CGFloat, high: CGFloat) in
                let (layer, index) = slots[item]
                let low = index > 0 ? places[order[layer][index - 1]] + gaps[layer][index - 1] : -.infinity
                let high = index < gaps[layer].count ? places[order[layer][index + 1]] - gaps[layer][index] : .infinity
                return (low, max(low, high))
            }
            let route = Self.route(through: limits, from: places[chain[0]], to: places[chain[chain.count - 1]])
            for (item, place) in zip(inner, route) { places[item] = place }
        }
    }

    /// One place for each gap, changing as seldom as possible.
    static func route(through limits: [(low: CGFloat, high: CGFloat)], from start: CGFloat, to end: CGFloat) -> [CGFloat] {
        var runs: [(low: CGFloat, high: CGFloat, count: Int)] = []
        for limit in limits {
            if let last = runs.last, max(last.low, limit.low) <= min(last.high, limit.high) {
                runs[runs.count - 1] = (max(last.low, limit.low), min(last.high, limit.high), last.count + 1)
            } else {
                runs.append((limit.low, limit.high, 1))
            }
        }
        var previous = start
        return runs.enumerated().flatMap { index, run -> [CGFloat] in
            let isLast = index == runs.count - 1
            let fitsStart = (run.low ... run.high).contains(previous) && !(run.low ... run.high).contains(end)
            previous = max(run.low, min(run.high, isLast && !fitsStart ? end : previous))
            return [CGFloat](repeating: previous, count: run.count)
        }
    }
}
