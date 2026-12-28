/// The board that a reply has drawn so far, whichever kind it is. Immutable: `applying` returns the next one.
///
///     board = splitter.feed(chunk).reduce(board) { $0.applying($1) }
///     SheetView(laidOut: SheetLayout.layout(board, in: size).growing())
public struct LiveBoard: Equatable, Sendable {
    enum Content: Equatable { case ink, lines, diagram, plane, text }

    /// Nodes, columns and charts, which the ink engine lays out.
    public let ink: Board
    /// Lines of math, diagrams, planes and text.
    public let math: MathBoard

    public init(ink: Board = Board(), math: MathBoard = MathBoard()) {
        self.ink = ink
        self.math = math
    }

    /// Speech and marks on the screen leave the board as it is.
    public func applying(_ piece: ReplyPiece) -> LiveBoard {
        switch piece {
        case .speech: return self
        case let .draw(command): return applying(command)
        case let .math(command): return applying(command)
        }
    }

    public func applying(_ command: DrawCommand) -> LiveBoard {
        switch command {
        case .board, .clear: return LiveBoard(ink: Board().applying(command))
        case let .focus(id): return LiveBoard(ink: ink.applying(command), math: math.focusing(id))
        default: return LiveBoard(ink: ink.applying(command), math: math)
        }
    }

    public func applying(_ command: MathCommand) -> LiveBoard {
        guard case .board = command else { return LiveBoard(ink: ink, math: math.applying(command)) }
        return LiveBoard(math: math.applying(command))
    }

    public var title: String { math.kind == nil ? ink.title : math.title }

    /// True when there is nothing to show, not even a title.
    public var isEmpty: Bool { title.isEmpty && ink.isEmpty && math.lines.isEmpty && math.objects.isEmpty && math.plane.matrix == nil && math.page.isEmpty }

    /// What to show: the kind that the board says it is, or what it holds when that is something else.
    var content: Content {
        switch math.kind {
        case .math where !math.lines.isEmpty: return .lines
        case .diagram where !math.objects.isEmpty: return .diagram
        case .plane where math.plane.matrix != nil: return .plane
        case .text where !math.page.isEmpty: return .text
        case .math, .diagram, .plane, .text, nil: break
        }
        if !(ink.nodes.isEmpty && ink.columns.isEmpty && ink.bars.isEmpty && ink.dots.isEmpty) { return .ink }
        if !math.lines.isEmpty { return .lines }
        if math.plane.matrix != nil { return .plane }
        if !math.page.isEmpty { return .text }
        return math.objects.isEmpty ? .ink : .diagram
    }
}
