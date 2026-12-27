import CoreGraphics

/// A line between two nodes of a part, by index. `id` is nil for a stand-in that only holds a place.
struct FlowLink {
    let from: Int
    let to: Int
    let id: Board.Edge.ID?
    let label: SizedLabel?
    /// True for the line that the newest node of a stream is still waiting for.
    var isExpected = false

    var isDrawn: Bool { id != nil }
}

struct FlowGroup {
    let id: String
    let title: SizedLabel?
}

/// Nodes that hang together by lines or groups. Each part is laid out alone.
struct FlowPart {
    let nodes: [SizedNode]
    /// Lines between two different nodes.
    let links: [FlowLink]
    /// Lines from a node to itself, by node.
    let loops: [Int: FlowLink]
    let groups: [FlowGroup]
    /// The group of each node, as an index into `groups`.
    let groupOf: [Int?]
    /// The place of each node from left to right, where that has a meaning, as in a search tree.
    var sideOrder: [Int]?
    var density = Density.airy
}

extension BoardLayout {
    static let lineLabelWidth: CGFloat = 116
    private static let longestWait = 5

    /// The connected parts of a board, in the order of their first nodes.
    static func parts(of board: Board, isTree: Bool, density: Density = .airy, measure: Measure) -> [FlowPart] {
        let nodes = sizedNodes(board, density: density, measure: measure)
        let lines = links(of: board, measure: measure)
        let links = lines.filter { $0.from != $0.to }
        let all = links + standIns(for: board.nodes, links: links, isTree: isTree)
        let groups = board.groups.filter { group in nodes.contains { $0.groupID == group.id } }.map {
            FlowGroup(id: $0.id, title: smallText($0.title, width: 220, measure: measure))
        }
        let loops = lines.filter { $0.from == $0.to }
        let owners = partOfEachNode(nodes, links: all)
        return Array(Set(owners)).sorted().map { owner in
            let part = part(nodes.indices.filter { owners[$0] == owner }, nodes: nodes, links: all, loops: loops, groups: groups, density: density)
            return isTree ? part.withSides() : part
        }
    }

    /// The lines whose two ends are on the board, by the index of their nodes.
    static func links(of board: Board, labelWidth: CGFloat = lineLabelWidth, measure: Measure) -> [FlowLink] {
        let index = Dictionary(board.nodes.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        return board.edges.compactMap { edge in
            guard let from = index[edge.from], let to = index[edge.to] else { return nil }
            return FlowLink(from: from, to: to, id: edge.id, label: smallText(edge.label, width: labelWidth, measure: measure))
        }
    }

    /// A node that arrives before its line is placed where that line usually puts it, so it need not move later:
    /// after the previous node in a flow, beside it in a tree or when that one is an end. Long runs of loose nodes break
    /// into rows.
    ///
    /// The newest node of a flow also shows the line it waits for, so that it never looks lost.
    private static func standIns(for nodes: [Board.Node], links: [FlowLink], isTree: Bool) -> [FlowLink] {
        let joined = Set(links.flatMap { [$0.from, $0.to] })
        var parents = Dictionary(links.map { ($0.to, $0.from) }, uniquingKeysWith: { first, _ in first })
        var wait = 0
        return nodes.indices.dropFirst().compactMap { node in
            guard !joined.contains(node) else {
                wait = 0
                return nil
            }
            wait += 1
            let isRowFull = wait % longestWait == 0
            if isRowFull, !isTree { return nil }
            let isBeside = (isTree && !isRowFull) || nodes[node - 1].kind == .result || nodes[node - 1].kind == .note
            let parent = isBeside ? parents[node - 1] ?? node - 1 : node - 1
            parents[node] = parent
            let isAwaited = !isTree && node == nodes.count - 1
            let id = isAwaited ? Board.Edge.ID(from: nodes[parent].id, to: nodes[node].id) : nil
            return FlowLink(from: parent, to: node, id: id, label: nil, isExpected: isAwaited)
        }
    }

    /// The lowest node index of the part each node belongs to.
    private static func partOfEachNode(_ nodes: [SizedNode], links: [FlowLink]) -> [Int] {
        let firstOfGroup = Dictionary(
            nodes.indices.compactMap { i in nodes[i].groupID.map { ($0, i) } }, uniquingKeysWith: { first, _ in first }
        )
        let ties = links.map { ($0.from, $0.to) } + nodes.indices.compactMap { i in
            nodes[i].groupID.flatMap { firstOfGroup[$0] }.map { (i, $0) }
        }
        var owner = Array(nodes.indices)
        func root(_ node: Int) -> Int { owner[node] == node ? node : root(owner[node]) }
        for (a, b) in ties {
            let (first, second) = (root(a), root(b))
            owner[max(first, second)] = min(first, second)
        }
        return nodes.indices.map(root)
    }

    private static func part(
        _ members: [Int], nodes: [SizedNode], links: [FlowLink], loops: [FlowLink], groups: [FlowGroup], density: Density
    ) -> FlowPart {
        let local = Dictionary(uniqueKeysWithValues: members.enumerated().map { ($1, $0) })
        func localized(_ links: [FlowLink]) -> [FlowLink] {
            links.compactMap { link in
                guard let from = local[link.from], let to = local[link.to] else { return nil }
                return FlowLink(from: from, to: to, id: link.id, label: link.label, isExpected: link.isExpected)
            }
        }
        let own = members.map { nodes[$0] }
        let ownGroups = groups.filter { group in own.contains { $0.groupID == group.id } }
        return FlowPart(
            nodes: own, links: localized(links),
            loops: Dictionary(localized(loops).map { ($0.from, $0) }, uniquingKeysWith: { first, _ in first }),
            groups: ownGroups, groupOf: own.map { node in ownGroups.firstIndex { $0.id == node.groupID } }, density: density
        )
    }
}

/// The layer of each node, and which links run against the flow to make that possible.
struct Ranking {
    let rank: [Int]
    let isReversed: [Bool]

    init(count: Int, links: [FlowLink]) {
        let (order, isReversed) = Self.sorted(count: count, links: links)
        let pairs = links.indices.map { isReversed[$0] ? (links[$0].to, links[$0].from) : (links[$0].from, links[$0].to) }
        var parents = [[Int]](repeating: [], count: count)
        var children = parents
        for (low, high) in pairs {
            parents[high].append(low)
            children[low].append(high)
        }
        var rank = [Int](repeating: 0, count: count)
        for node in order { rank[node] = (parents[node].map { rank[$0] }.max() ?? -1) + 1 }
        // A node with more lines out than in sits right before what it leads to, which keeps lines short.
        for node in order.reversed() where children[node].count > parents[node].count {
            rank[node] = (children[node].map { rank[$0] }.min() ?? 1) - 1
        }
        let first = rank.min() ?? 0
        self.rank = rank.map { $0 - first }
        self.isReversed = isReversed
    }

    /// Nodes in an order where every link points ahead, except those marked reversed.
    /// Goes by arrival, so the node that was named first leads a loop, and keeps the lead when the loop closes.
    private static func sorted(count: Int, links: [FlowLink]) -> (order: [Int], isReversed: [Bool]) {
        var outgoing = [[Int]](repeating: [], count: count)
        for (index, link) in links.enumerated() { outgoing[link.from].append(index) }
        var isReversed = [Bool](repeating: false, count: links.count)
        var isOpen = [Bool](repeating: false, count: count)
        var isSeen = isOpen
        var finished: [Int] = []
        func visit(_ node: Int) {
            guard !isSeen[node] else { return }
            isSeen[node] = true
            isOpen[node] = true
            for link in outgoing[node] {
                if isOpen[links[link].to] { isReversed[link] = true } else { visit(links[link].to) }
            }
            isOpen[node] = false
            finished.append(node)
        }
        for node in 0 ..< count { visit(node) }
        return (finished.reversed(), isReversed)
    }
}
