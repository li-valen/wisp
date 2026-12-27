import CoreGraphics
import Foundation

/// Trees in which left and right mean something.
///
/// In a search tree a lone child has to hang to its side of the parent, or the drawing hides the one thing it is about.
/// The free side gets a stand-in, which takes up room and is never drawn: its id is on no board.
extension FlowPart {
    private enum Side { case left, right }

    private static let standInWidth: CGFloat = 30

    /// The same part with nodes in order from left to right, or unchanged when the sides are not known.
    func withSides() -> FlowPart {
        guard groups.isEmpty, loops.isEmpty, links.count == nodes.count - 1, links.count > 0,
              Set(links.map(\.to)).count == links.count, let sides = sides() else { return self }
        let lone = links.indices.filter { index in links.filter { $0.from == links[index].from }.count == 1 }
        let standIns = lone.enumerated().map { offset, index in
            FlowLink(from: links[index].from, to: nodes.count + offset, id: nil, label: nil)
        }
        let standInSides = lone.map { sides[$0] == .left ? Side.right : .left }
        let height = nodes.map(\.size.height).min() ?? 0
        let fillers = standIns.map { link in
            SizedNode(
                node: Board.Node(id: "\u{0}beside \(nodes[link.from].node.id)", text: ""), shape: .rounded(radius: 0),
                size: CGSize(width: Self.standInWidth, height: height), textSize: .zero, groupID: nil
            )
        }
        let all = links + standIns
        return FlowPart(
            nodes: nodes + fillers, links: all, loops: loops, groups: groups, groupOf: groupOf + fillers.map { _ in nil },
            sideOrder: Self.places(count: nodes.count + fillers.count, links: all, sides: sides + standInSides), density: density
        )
    }

    /// The side of each link's child. Nil unless all are known and no parent has two on one side.
    private func sides() -> [Side]? {
        let numbers = nodes.map { Double($0.node.text.trimmingCharacters(in: .whitespaces)) }
        let isNumeric = numbers.allSatisfy { $0 != nil }
        let sides = links.compactMap { link -> Side? in
            guard isNumeric, let child = numbers[link.to], let parent = numbers[link.from] else { return Self.side(named: link.label?.text) }
            return child < parent ? .left : .right
        }
        guard sides.count == links.count else { return nil }
        let taken = Set(zip(links, sides).map { "\($0.from) \($1)" })
        return taken.count == links.count ? sides : nil
    }

    private static func side(named label: String?) -> Side? {
        switch label?.lowercased() {
        case "left", "smaller", "less", "lower", "before", "<": return .left
        case "right", "larger", "bigger", "greater", "more", "higher", "after", ">": return .right
        default: return nil
        }
    }

    /// Left children first, then the parent, then right ones.
    private static func places(count: Int, links: [FlowLink], sides: [Side]) -> [Int] {
        var children = [(left: Int?, right: Int?)](repeating: (nil, nil), count: count)
        for (link, side) in zip(links, sides) {
            if side == .left { children[link.from].left = link.to } else { children[link.from].right = link.to }
        }
        let root = Set(0 ..< count).subtracting(links.map(\.to)).first ?? 0
        var (places, next, open, node) = ([Int](repeating: 0, count: count), 0, [Int](), Optional(root))
        while node != nil || !open.isEmpty {
            while let current = node {
                open.append(current)
                node = children[current].left
            }
            let current = open.removeLast()
            places[current] = next
            next += 1
            node = children[current].right
        }
        return places
    }
}
