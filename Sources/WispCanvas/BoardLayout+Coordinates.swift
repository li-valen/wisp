import CoreGraphics

/// Places the items of each layer across the flow: parents over the middle of their children, chains straight, and long
/// lines with as few bends as the nodes allow. Items always keep their order and their distance, so nothing overlaps.
struct CrossPositions {
    private static let rounds = 5
    private static let polishes = 4
    private static let straightenings = 3
    /// Lines give way to nodes. Heavier ones would push nodes out of line by a visible bit.
    private static let lineWeight: CGFloat = 0.0002
    private static let slightBend: CGFloat = 16
    private static let looseWeight: CGFloat = 0.01

    let graph: LayerGraph
    let order: [[Int]]
    /// The separation from each item to the next one in its layer.
    private let gaps: [[CGFloat]]
    private let upAnchors: Neighbors
    private let downAnchors: Neighbors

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
            let cost = cost(places)
            guard cost < lowest - 0.5 else { break }
            (best, lowest) = (places, cost)
        }
        for _ in 0 ..< Self.polishes {
            places = swept(swept(best, isDownward: true, keepsSiblings: true), isDownward: false)
            let cost = cost(places)
            guard cost < lowest else { break }
            (best, lowest) = (places, cost)
        }
        return aroundNodes((0 ..< Self.straightenings).reduce(best) { places, _ in straightened(places) })
    }

    /// What each item lines up with before and after it. A node looks at the nodes one layer away, through their
    /// labels, and at a long line only when it has nothing else.
    private static func anchors(_ graph: LayerGraph) -> (up: Neighbors, down: Neighbors) {
        let count = graph.items.count
        // A line that only passes the labels of other lines still joins neighbors.
        let short = graph.chains.filter { chain in
            chain.dropFirst().dropLast().allSatisfy { graph.isLabelLayer[graph.items[$0].layer] }
        }
        let direct = short.map { ($0[0], $0[$0.count - 1]) }
        func anchors(_ direct: Neighbors, _ all: Neighbors) -> Neighbors {
            Neighbors(count: count, pairs: (0 ..< count).flatMap { item -> [(Int, Int)] in
                let source = graph.items[item].role == .node && !direct.range(of: item).isEmpty ? direct : all
                return source.range(of: item).map { (item, source.values[$0]) }
            })
        }
        return (
            anchors(Neighbors(count: count, pairs: direct.map { ($0.1, $0.0) }), graph.up),
            anchors(Neighbors(count: count, pairs: direct), graph.down)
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

    /// The length of the lines across the flow. A line that is nearly straight looks like a mistake, so it costs extra.
    private func cost(_ places: [CGFloat]) -> CGFloat {
        graph.chains.reduce(0) { sum, chain in
            let distance = abs(places[chain[0]] - places[chain[chain.count - 1]])
            return sum + distance + min(distance, Self.slightBend) * 2
        }
    }

    /// Moves each layer as near to its anchors as the distances allow. With `keepsSiblings`, the children of a node move
    /// as one, so that the middle one ends up right below it even when their widths differ.
    private func swept(_ start: [CGFloat], isDownward: Bool, keepsSiblings: Bool = false) -> [CGFloat] {
        let anchors = isDownward ? upAnchors : downAnchors
        var places = start
        for step in order.indices {
            let layer = isDownward ? step : order.count - 1 - step
            let goals = order[layer].map { item -> Goal in
                let range = anchors.range(of: item)
                guard !range.isEmpty else { return Goal(place: places[item], weight: Self.looseWeight * weight(of: item)) }
                let middle = Self.middle(of: anchors.values[range], in: places)
                let shift = keepsSiblings && range.count == 1 ? offset(of: item, under: anchors.values[range.lowerBound], in: places) : 0
                return Goal(place: middle + shift, weight: weight(of: item))
            }
            for (item, place) in zip(order[layer], Goal.nearest(goals, gaps: gaps[layer])) { places[item] = place }
        }
        return places
    }

    /// How far a child is from the middle of all children of its parent.
    private func offset(of item: Int, under parent: Int, in places: [CGFloat]) -> CGFloat {
        let children = downAnchors.range(of: parent)
        return children.isEmpty ? 0 : places[item] - Self.middle(of: downAnchors.values[children], in: places)
    }

    /// The median, which puts a parent of three right above the second.
    private static func middle(of items: ArraySlice<Int>, in places: [CGFloat]) -> CGFloat {
        guard items.count > 2 else { return items.reduce(0) { $0 + places[$1] } / CGFloat(items.count) }
        let sorted = items.map { places[$0] }.sorted()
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
        guard goals.count > 1 else { return goals.map(\.place) }
        var result = [CGFloat](repeating: 0, count: goals.count)
        for index in gaps.indices { result[index + 1] = result[index] + gaps[index] }
        var blocks: [(sum: CGFloat, weight: CGFloat, count: Int)] = []
        blocks.reserveCapacity(goals.count)
        for (goal, offset) in zip(goals, result) {
            var block = (sum: (goal.place - offset) * goal.weight, weight: goal.weight, count: 1)
            while let last = blocks.last, last.sum / last.weight > block.sum / block.weight {
                block = (last.sum + block.sum, last.weight + block.weight, last.count + block.count)
                blocks.removeLast()
            }
            blocks.append(block)
        }
        var index = 0
        for block in blocks {
            for _ in 0 ..< block.count {
                result[index] += block.sum / block.weight
                index += 1
            }
        }
        return result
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

    /// Lines that run back go around the nodes in between, on a lane past all of them. See `LayerGraph.turnSide`.
    func aroundNodes(_ start: [CGFloat]) -> [CGFloat] {
        graph.chains.indices.filter { graph.isReversed[$0] && graph.chains[$0].count > 2 }.reduce(into: start) { places, link in
            let chain = graph.chains[link]
            guard let side = [CGFloat(1), -1].first(where: { side in chain.allSatisfy { isOutermost($0, side: side) } }) else { return }
            let ends = [chain[0], chain[chain.count - 1]].map { node in
                places[node] * side + (side > 0 ? graph.items[node].after : graph.items[node].before) + LayerGraph.laneClearance
            }
            let inner = chain.dropFirst().dropLast()
            let lane = inner.compactMap { nearestLane(for: $0, side: side, in: places) }.reduce(max(ends[0], ends[1])) { max($0, $1) }
            for item in inner { places[item] = lane * side }
        }
    }

    private func isOutermost(_ item: Int, side: CGFloat) -> Bool {
        let layer = order[graph.items[item].layer]
        return (side > 0 ? layer.last : layer.first) == item
    }

    /// How near an outermost item can be to the next one in, measured toward `side`.
    private func nearestLane(for item: Int, side: CGFloat, in places: [CGFloat]) -> CGFloat? {
        let layer = order[graph.items[item].layer]
        guard layer.count > 1 else { return nil }
        let neighbor = side > 0 ? layer[layer.count - 2] : layer[1]
        return places[neighbor] * side + (side > 0 ? graph.separation(neighbor, item) : graph.separation(item, neighbor))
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
