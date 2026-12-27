import CoreGraphics

/// The outline of a node.
public enum NodeShape: Equatable, Sendable {
    case rounded(radius: CGFloat)
    /// Corners at the middle of each side of the frame.
    case diamond

    public func path(in frame: CGRect) -> CGPath {
        switch self {
        case let .rounded(radius):
            let corner = max(0, min(radius, frame.width / 2, frame.height / 2))
            return CGPath(roundedRect: frame, cornerWidth: corner, cornerHeight: corner, transform: nil)
        case .diamond:
            let path = CGMutablePath()
            path.addLines(between: [
                CGPoint(x: frame.midX, y: frame.minY), CGPoint(x: frame.maxX, y: frame.midY),
                CGPoint(x: frame.midX, y: frame.maxY), CGPoint(x: frame.minX, y: frame.midY),
            ])
            path.closeSubpath()
            return path
        }
    }
}

extension NodeShape {
    /// How far the border is from the center line, for a line that leaves `offset` beside the middle.
    /// `half` is half the node along the line and `across` is half of it across the line.
    func reach(half: CGFloat, across: CGFloat, offset: CGFloat) -> CGFloat {
        switch self {
        case .diamond:
            return half * max(0, 1 - abs(offset) / max(across, 0.001))
        case let .rounded(radius):
            let corner = min(radius, half, across)
            let past = min(max(0, abs(offset) - (across - corner)), corner)
            return half - corner + (corner * corner - past * past).squareRoot()
        }
    }

    func contains(_ point: CGPoint, in frame: CGRect) -> Bool {
        let (x, y) = (abs(point.x - frame.midX), abs(point.y - frame.midY))
        guard y <= frame.height / 2 else { return false }
        return x <= reach(half: frame.width / 2, across: frame.height / 2, offset: y)
    }

    func scaled(by scale: CGFloat) -> NodeShape {
        guard case let .rounded(radius) = self else { return self }
        return .rounded(radius: radius * scale)
    }
}

/// Text and the room it takes.
struct SizedLabel {
    let text: String
    let size: CGSize

    func label(at origin: CGPoint) -> LaidOutBoard.Label {
        LaidOutBoard.Label(text: text, frame: CGRect(origin: origin, size: size))
    }

    func label(centeredAt center: CGPoint) -> LaidOutBoard.Label {
        LaidOutBoard.Label(text: text, frame: CGRect(center: center, size: size))
    }
}

/// A node with its size and shape, and no place yet.
struct SizedNode {
    let node: Board.Node
    let shape: NodeShape
    let size: CGSize
    let textSize: CGSize
    let groupID: String?

    func placed(at center: CGPoint) -> LaidOutBoard.Node {
        LaidOutBoard.Node(
            id: node.id, text: node.text, kind: node.kind, shape: shape, frame: CGRect(center: center, size: size),
            textFrame: CGRect(center: center, size: textSize), groupID: groupID
        )
    }
}

extension BoardLayout {
    /// How much larger a heading is than a note, with a little to spare for its weight.
    static let headingScale: CGFloat = 1.27
    private static let smallestNode = CGSize(width: 64, height: 38)
    /// A runaway measurement must not produce a board that is all one node.
    private static let longestSide: CGFloat = 2000

    static func text(_ text: String, _ kind: NodeKind, width: CGFloat, measure: Measure) -> SizedLabel {
        let size = measure(text, kind, width)
        func clean(_ side: CGFloat) -> CGFloat { side.isFinite ? min(max(side, 0), longestSide) : 0 }
        return SizedLabel(text: text, size: CGSize(width: clean(size.width), height: clean(size.height)))
    }

    /// Titles of columns and the values of bars are set larger than any node. They are measured as notes, in narrower lines,
    /// and then enlarged.
    static func heading(_ text: String, width: CGFloat, measure: Measure) -> SizedLabel {
        let label = self.text(text, .note, width: width / headingScale, measure: measure)
        return SizedLabel(text: text, size: CGSize(width: (label.size.width * headingScale).rounded(.up), height: label.size.height * headingScale))
    }

    /// Labels of lines, groups and charts are measured as notes. Nil for an empty text.
    static func smallText(_ text: String, width: CGFloat, measure: Measure) -> SizedLabel? {
        text.isEmpty ? nil : self.text(text, .note, width: width, measure: measure)
    }

    /// Compact nodes break their text sooner, which makes a long flow shorter without making it smaller.
    static func sizedNodes(_ board: Board, density: Density = .airy, measure: Measure) -> [SizedNode] {
        let groupIDs = board.groups.reduce(into: [String: String]()) { found, group in
            for member in group.members where found[member] == nil { found[member] = group.id }
        }
        return board.nodes.map { node in
            let style = NodeStyle(kind: node.kind, density: density)
            let width = density == .airy ? style.textWidth : max(style.textWidth, longestWord(in: node, measure: measure))
            let label = text(node.text, node.kind, width: width, measure: measure)
            let size = style.size(around: label.size, atLeast: smallestNode)
            return SizedNode(
                node: node, shape: style.shape(height: size.height), size: size, textSize: label.size, groupID: groupIDs[node.id]
            )
        }
    }
}

private extension BoardLayout {
    /// A narrow node must not break a word in two, unless not even a wide one could hold it.
    static func longestWord(in node: Board.Node, measure: Measure) -> CGFloat {
        let widest = NodeStyle(kind: node.kind).textWidth
        let words = node.text.split(separator: " ").map { text(String($0), node.kind, width: widest, measure: measure).size.width }
        return min(words.max() ?? 0, widest)
    }
}

/// How closely a board is packed. A board that is too large gives up air first, and the size of its type last.
enum Density {
    case airy
    /// Text breaks sooner, which makes nodes narrower.
    case compact
    /// Nodes also stand closer together.
    case tight

    /// Scales the gaps between nodes.
    var gap: CGFloat { self == .tight ? 0.66 : 1 }
}

/// The room around the text of each kind of node.
struct NodeStyle {
    let kind: NodeKind
    var density = Density.airy

    private var isCompact: Bool { density != .airy }

    /// A diamond with narrow text gets tall instead of small, so it is the last to change.
    var textWidth: CGFloat {
        switch density {
        case .airy: return kind == .decision ? 122 : 164
        case .compact: return kind == .decision ? 104 : 92
        case .tight: return kind == .decision ? 80 : 78
        }
    }

    func shape(height: CGFloat) -> NodeShape {
        switch kind {
        case .decision: return .diamond
        case .start: return .rounded(radius: min(height / 2, 24))
        case .result: return .rounded(radius: min(height / 2, 16))
        case .step: return .rounded(radius: 12)
        case .data: return .rounded(radius: 6)
        case .note: return .rounded(radius: 4)
        }
    }

    func size(around text: CGSize, atLeast smallest: CGSize) -> CGSize {
        if kind == .decision {
            // A w by h box fits a W by H diamond when w/W + h/H <= 1. This one is wide rather than tall.
            return CGSize(width: max((text.width + 12) * 1.55, 96), height: max((text.height + 6) * 2.82, 60))
        }
        let padding = CGSize(width: (kind == .start ? 40 : 32) - (isCompact ? 6 : 0), height: isCompact ? 18 : 22)
        return CGSize(
            width: max(text.width + padding.width, smallest.width).rounded(.up),
            height: max(text.height + padding.height, smallest.height).rounded(.up)
        )
    }
}
