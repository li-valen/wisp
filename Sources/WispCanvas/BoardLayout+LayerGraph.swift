import CoreGraphics

/// The way a flow runs. Layouts work along it (`main`) and across it (`cross`), so both ways share their code.
enum FlowAxis {
    case right, down

    func main(_ size: CGSize) -> CGFloat { self == .right ? size.width : size.height }
    func cross(_ size: CGSize) -> CGFloat { self == .right ? size.height : size.width }

    func point(_ main: CGFloat, _ cross: CGFloat) -> CGPoint {
        self == .right ? CGPoint(x: main, y: cross) : CGPoint(x: cross, y: main)
    }

    func rect(main: CGFloat, cross: CGFloat, length: CGFloat, breadth: CGFloat) -> CGRect {
        self == .right ? CGRect(x: main, y: cross, width: length, height: breadth)
            : CGRect(x: cross, y: main, width: breadth, height: length)
    }
}

/// The neighbors of every item in one array, which is far faster to walk than an array for each.
struct Neighbors {
    let values: [Int]
    private let starts: [Int]

    init(count: Int, pairs: [(item: Int, neighbor: Int)]) {
        var starts = [Int](repeating: 0, count: count + 1)
        for pair in pairs { starts[pair.item + 1] += 1 }
        for item in 0 ..< count { starts[item + 1] += starts[item] }
        var next = starts
        var values = [Int](repeating: 0, count: pairs.count)
        for pair in pairs {
            values[next[pair.item]] = pair.neighbor
            next[pair.item] += 1
        }
        self.values = values
        self.starts = starts
    }

    func range(of item: Int) -> Range<Int> { starts[item] ..< starts[item + 1] }
}

/// A part split into layers. A link that passes a layer has an item of its own there, which keeps a lane free for its
/// line, and a label has an item in a layer between those of the nodes. The first items are the nodes, in order.
struct LayerGraph {
    enum Role { case node, bend, label, spacer }

    struct Item {
        let role: Role
        let layer: Int
        /// How far it reaches to each side of its line across the flow.
        let before: CGFloat
        let after: CGFloat
        let main: CGFloat
        let group: Int?
    }

    static let labelGap: CGFloat = 6
    private static let lane: CGFloat = 3

    let part: FlowPart
    let axis: FlowAxis
    let items: [Item]
    /// The items of each link, from its earlier layer to its later one.
    let chains: [[Int]]
    let isReversed: [Bool]
    /// The items of each layer in order of arrival, links after nodes.
    let layers: [[Int]]
    let isLabelLayer: [Bool]
    /// Neighbors in the layers before and after.
    let up: Neighbors
    let down: Neighbors

    init(part: FlowPart, axis: FlowAxis) {
        let ranking = Ranking(count: part.nodes.count, links: part.links)
        let plan = LayerPlan(ranking: ranking, links: part.links)
        var items = part.nodes.indices.map { Self.nodeItem($0, of: part, axis: axis, layer: plan.nodeLayers[ranking.rank[$0]]) }
        var chains: [[Int]] = []
        for (index, link) in part.links.enumerated() {
            let ends = ranking.isReversed[index] ? (link.to, link.from) : (link.from, link.to)
            let group = part.groupOf[link.from] == part.groupOf[link.to] ? part.groupOf[link.from] : nil
            let inner = (items[ends.0].layer + 1 ..< items[ends.1].layer).map { layer in
                layer == plan.labelLayerOfLink[index]
                    ? Self.labelItem(link.label, axis: axis, layer: layer, group: group)
                    : Item(role: .bend, layer: layer, before: Self.lane, after: Self.lane, main: 0, group: group)
            }
            chains.append([ends.0] + (items.count ..< items.count + inner.count) + [ends.1])
            items += inner
        }
        items += Self.spacers(for: items, groupCount: part.groups.count)
        self.part = part
        self.axis = axis
        self.items = items
        self.chains = chains
        isReversed = ranking.isReversed
        isLabelLayer = plan.isLabelLayer
        let arrival = items.indices.reduce(into: [[Int]](repeating: [], count: plan.isLabelLayer.count)) { $0[items[$1].layer].append($1) }
        layers = part.sideOrder.map { Self.arranged(arrival, by: $0, chains: chains) } ?? arrival
        let pairs = chains.flatMap { Array(zip($0, $0.dropFirst())) }
        up = Neighbors(count: items.count, pairs: pairs.map { ($0.1, $0.0) })
        down = Neighbors(count: items.count, pairs: pairs)
    }

    /// Layers from left to right. What belongs to a link goes with the node that the link leads to.
    private static func arranged(_ layers: [[Int]], by sideOrder: [Int], chains: [[Int]]) -> [[Int]] {
        let ends = chains.reduce(into: [Int: Int]()) { ends, chain in
            for item in chain.dropFirst().dropLast() { ends[item] = chain[chain.count - 1] }
        }
        func place(_ item: Int) -> Int { sideOrder[ends[item] ?? item] }
        return layers.map { $0.sorted { place($0) < place($1) } }
    }

    private static func nodeItem(_ index: Int, of part: FlowPart, axis: FlowAxis, layer: Int) -> Item {
        let size = part.nodes[index].size
        let half = axis.cross(size) / 2
        let loop = part.loops[index]
        let loopRoom = loop == nil ? 0 : LoopCurve.room + (loop?.label.map { axis.cross($0.size) + labelGap } ?? 0)
        let labelLength = loop?.label.map { axis.main($0.size) } ?? 0
        return Item(
            role: .node, layer: layer, before: half, after: half + loopRoom, main: max(axis.main(size), labelLength),
            group: part.groupOf[index]
        )
    }

    /// The label sits beside its line: above it when the flow runs right, to its right when it runs down.
    private static func labelItem(_ label: SizedLabel?, axis: FlowAxis, layer: Int, group: Int?) -> Item {
        let size = label?.size ?? .zero
        let room = axis.cross(size) + labelGap
        return Item(
            role: .label, layer: layer, before: axis == .right ? room : lane, after: axis == .right ? lane : room,
            main: axis.main(size), group: group
        )
    }

    /// Holds the place of a group in layers between its members, so that nothing else settles there.
    private static func spacers(for items: [Item], groupCount: Int) -> [Item] {
        (0 ..< groupCount).flatMap { group -> [Item] in
            let layers = Set(items.filter { $0.group == group }.map(\.layer))
            guard let first = layers.min(), let last = layers.max() else { return [] }
            return (first ... last).filter { !layers.contains($0) }.map {
                Item(role: .spacer, layer: $0, before: 0, after: 0, main: 0, group: group)
            }
        }
    }
}

extension LayerGraph {
    /// The least distance between the lines of two items that are next to each other.
    func separation(_ first: Int, _ second: Int) -> CGFloat {
        let (a, b) = (items[first], items[second])
        let gap: CGFloat
        switch (a.role, b.role) {
        case (.node, .node): gap = (axis == .right ? 22 : 28) * part.density.gap
        case (.node, _), (_, .node): gap = 14
        default: gap = 10
        }
        return a.after + gap + b.before
    }
}

/// Which layers hold nodes and which hold the labels of the lines between them.
private struct LayerPlan {
    let nodeLayers: [Int]
    let labelLayerOfLink: [Int?]
    let isLabelLayer: [Bool]

    /// A label goes right after the node its line leaves, where "yes" and "no" are read together.
    init(ranking: Ranking, links: [FlowLink]) {
        let gaps = links.indices.map { index -> Int? in
            guard links[index].label != nil else { return nil }
            let rank = ranking.rank[links[index].from]
            return ranking.isReversed[index] ? rank - 1 : rank
        }
        let labelled = Set(gaps.compactMap { $0 })
        let last = ranking.rank.max() ?? 0
        let nodeLayers = (0 ... last).map { rank in rank + labelled.filter { $0 < rank }.count }
        self.nodeLayers = nodeLayers
        labelLayerOfLink = gaps.map { gap in gap.map { nodeLayers[$0] + 1 } }
        isLabelLayer = (0 ... last).flatMap { labelled.contains($0) ? [false, true] : [false] }
    }
}
