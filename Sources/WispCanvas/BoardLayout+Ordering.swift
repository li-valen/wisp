import CoreGraphics

/// Orders the items of each layer so that few lines cross.
///
/// It starts from the order of arrival and only takes an order that crosses less, so a board that needs no change keeps
/// its order, and nodes do not trade places while it streams in.
struct LayerOrder {
    private static let sweeps = 10
    private static let patience = 4

    let graph: LayerGraph
    /// Groups keep this order in every layer. Empty while groups are ignored.
    let groupRanks: [Int]

    static func best(for graph: LayerGraph) -> [[Int]] {
        let free = LayerOrder(graph: graph, groupRanks: []).reduced(graph.layers)
        guard !graph.part.groups.isEmpty else { return free }
        let grouped = LayerOrder(graph: graph, groupRanks: ranks(of: graph, in: free))
        let none = [CGFloat](repeating: .nan, count: graph.items.count)
        return grouped.reduced(free.map { grouped.arranged($0, keys: none) })
    }

    /// Groups from first to last by the average place of their members.
    private static func ranks(of graph: LayerGraph, in order: [[Int]]) -> [Int] {
        var totals = [(sum: CGFloat, count: CGFloat)](repeating: (0, 0), count: graph.part.groups.count)
        for layer in order {
            for (place, item) in layer.enumerated() {
                guard let group = graph.items[item].group else { continue }
                totals[group].sum += (CGFloat(place) + 0.5) / CGFloat(layer.count)
                totals[group].count += 1
            }
        }
        let means = totals.map { $0.sum / max($0.count, 1) }
        let sorted = means.indices.sorted { (means[$0], $0) < (means[$1], $1) }
        return means.indices.map { sorted.firstIndex(of: $0) ?? 0 }
    }

    private func reduced(_ start: [[Int]]) -> [[Int]] {
        var best = start
        var fewest = crossings(start)
        var current = start
        var stale = 0
        for sweep in 0 ..< Self.sweeps where fewest > 0 && stale < Self.patience {
            current = swept(current, isDownward: sweep % 2 == 0)
            let swapped = swappingNeighbors(current)
            let count = crossings(swapped)
            stale = count < fewest ? 0 : stale + 1
            if count < fewest { (best, fewest) = (swapped, count) }
        }
        return best
    }
}

// MARK: - Sorting by neighbors

/// Keys are places in the next layer over, by item, and not a number for an item without a line there.
private extension LayerOrder {
    /// Sorts each layer by the average place of its neighbors in the layer just done.
    func swept(_ order: [[Int]], isDownward: Bool) -> [[Int]] {
        var result = order
        var place = places(order)
        var keys = [CGFloat](repeating: .nan, count: graph.items.count)
        let neighbors = isDownward ? graph.up : graph.down
        for step in order.indices {
            let layer = isDownward ? step : order.count - 1 - step
            for item in result[layer] {
                let range = neighbors.range(of: item)
                guard !range.isEmpty else { continue }
                var sum = 0
                for index in range { sum += place[neighbors.values[index]] }
                keys[item] = CGFloat(sum) / CGFloat(range.count)
            }
            result[layer] = arranged(result[layer], keys: keys)
            for (index, item) in result[layer].enumerated() { place[item] = index }
        }
        return result
    }

    func places(_ order: [[Int]]) -> [Int] {
        var places = [Int](repeating: 0, count: graph.items.count)
        for layer in order {
            for (index, item) in layer.enumerated() { places[item] = index }
        }
        return places
    }

    /// Sorts a layer by key. Items without one stay where they are, and the items of a group stay together.
    func arranged(_ layer: [Int], keys: [CGFloat]) -> [Int] {
        guard !groupRanks.isEmpty, layer.contains(where: { graph.items[$0].group != nil }) else {
            return Self.sorted(layer) { keys[$0] }
        }
        var clusters: [[Int]] = []
        var clusterOfGroup: [Int: Int] = [:]
        for item in layer {
            guard let group = graph.items[item].group else {
                clusters.append([item])
                continue
            }
            if let cluster = clusterOfGroup[group] { clusters[cluster].append(item) } else {
                clusterOfGroup[group] = clusters.count
                clusters.append([item])
            }
        }
        let sorted = Self.sorted(clusters.map { Self.sorted($0) { keys[$0] } }) { cluster in
            let known = cluster.map { keys[$0] }.filter { !$0.isNaN }
            return known.reduce(0, +) / CGFloat(known.count)
        }
        return inGroupOrder(sorted).flatMap { $0 }
    }

    func inGroupOrder(_ clusters: [[Int]]) -> [[Int]] {
        let slots = clusters.indices.filter { graph.items[clusters[$0][0]].group != nil }
        let ranked = slots.sorted { rank(clusters[$0]) < rank(clusters[$1]) }
        return zip(slots, ranked).reduce(into: clusters) { $0[$1.0] = clusters[$1.1] }
    }

    func rank(_ cluster: [Int]) -> Int { graph.items[cluster[0]].group.map { groupRanks[$0] } ?? 0 }

    static func sorted<Element>(_ elements: [Element], by key: (Element) -> CGFloat) -> [Element] {
        var highest = -CGFloat.infinity
        let isSorted = elements.allSatisfy { element in
            let value = key(element)
            guard !value.isNaN else { return true }
            defer { highest = value }
            return value >= highest
        }
        guard !isSorted else { return elements }
        let keyed = elements.indices.map { (index: $0, key: key(elements[$0])) }.filter { !$0.key.isNaN }
        let sorted = keyed.sorted { ($0.key, $0.index) < ($1.key, $1.index) }
        return zip(keyed, sorted).reduce(into: elements) { $0[$1.0.index] = elements[$1.1.index] }
    }
}

// MARK: - Crossings

private extension LayerOrder {
    func crossings(_ order: [[Int]]) -> Int {
        let place = places(order)
        let lines = graph.down
        var ended = [Int](repeating: 0, count: order.map(\.count).max() ?? 0)
        var total = 0
        for layer in order.indices.dropLast() {
            let width = order[layer + 1].count
            for index in 0 ..< width { ended[index] = 0 }
            for item in order[layer] {
                // Counts lines of earlier items that end after this one, then adds its own.
                for line in lines.range(of: item) {
                    for index in place[lines.values[line]] + 1 ..< max(width, place[lines.values[line]] + 1) { total += ended[index] }
                }
                for line in lines.range(of: item) { ended[place[lines.values[line]]] += 1 }
            }
        }
        return total
    }

    /// Swaps items that are next to each other wherever that alone removes crossings, or restores the order of arrival
    /// at no cost.
    func swappingNeighbors(_ order: [[Int]]) -> [[Int]] {
        var result = order
        var place = places(order)
        for layer in order.indices {
            for index in result[layer].indices.dropLast() {
                let (first, second) = (result[layer][index], result[layer][index + 1])
                guard groupRanks.isEmpty || graph.items[first].group == graph.items[second].group else { continue }
                let gain = gain(first, second, graph.up, place) + gain(first, second, graph.down, place)
                guard gain > 0 || (gain == 0 && first > second) else { continue }
                result[layer].swapAt(index, index + 1)
                (place[first], place[second]) = (index + 1, index)
            }
        }
        return result
    }

    /// How many crossings between the lines of two items go away when they swap.
    func gain(_ first: Int, _ second: Int, _ lines: Neighbors, _ place: [Int]) -> Int {
        var gain = 0
        for a in lines.range(of: first) {
            for b in lines.range(of: second) { gain += (place[lines.values[a]] - place[lines.values[b]]).signum() }
        }
        return gain
    }
}
