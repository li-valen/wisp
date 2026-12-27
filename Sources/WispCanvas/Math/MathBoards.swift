import CoreGraphics
import WispMath

/// Any board with a place for everything on it: one of the engine's, lines of math, or a diagram.
public enum LaidOutSheet: Equatable, Sendable {
    case ink(LaidOutBoard)
    case lines(LaidOutMathBoard)
    case diagram(LaidOutDiagram)

    public var size: CGSize {
        switch self {
        case let .ink(board): return board.size
        case let .lines(board): return board.size
        case let .diagram(board): return board.size
        }
    }

    /// The board while it streams in. Things stay where they are, and the paper grows with them.
    public func growing() -> LaidOutSheet {
        switch self {
        case let .ink(board): return .ink(board.growing())
        case let .lines(board): return .lines(board.growing())
        case let .diagram(board): return .diagram(board.growing())
        }
    }

    /// The board when the reply is over: as large as its room allows, on paper that is then cut down to it.
    public func settled() -> LaidOutSheet {
        switch self {
        case let .ink(board): return .ink(board.settled())
        case let .lines(board): return .lines(board.settled())
        case let .diagram(board): return .diagram(board.settled())
        }
    }

    /// What VoiceOver says for the whole board, with formulas as they are read.
    var spokenSummary: String {
        switch self {
        case let .ink(board): return MathText.spoken(board.spokenSummary)
        case let .lines(board): return board.spokenSummary
        case let .diagram(board): return board.spokenSummary
        }
    }
}

/// Lays out any board. A pure function of its input, so it can run off the main thread.
public enum SheetLayout {
    private enum Content { case ink, lines, diagram }

    public static func layout(_ board: Board, in size: CGSize) -> LaidOutSheet { layout(board, preferring: size, upTo: size) }

    /// `room` is what the screen can spare for a board that would be too small to read in the preferred size.
    public static func layout(_ board: Board, preferring size: CGSize, upTo room: CGSize) -> LaidOutSheet {
        let most = CGSize(width: max(size.width, room.width), height: max(size.height, room.height))
        switch content(of: board) {
        case .ink: return .ink(BoardLayout.layout(board, preferring: size, upTo: room))
        case .lines: return .lines(roomiest(size, most, { MathBoardLayout.layout(board, in: $0) }, isReadable: { $0.em >= MathBoardLayout.readableSize }))
        case .diagram: return .diagram(roomiest(size, most, { DiagramLayout.layout(board, in: $0) }, isReadable: { $0.scale >= DiagramMetrics.readableScale }))
        }
    }

    /// The preferred size when that is enough, or else all the room there is.
    private static func roomiest<Laid>(_ size: CGSize, _ most: CGSize, _ layout: (CGSize) -> Laid, isReadable: (Laid) -> Bool) -> Laid {
        let first = layout(size)
        return isReadable(first) || size == most ? first : layout(most)
    }

    /// What the board says it is, or what it holds when that is something else.
    private static func content(of board: Board) -> Content {
        let hasInk = !(board.nodes.isEmpty && board.columns.isEmpty && board.bars.isEmpty && board.dots.isEmpty)
        switch board.mathKind {
        case .math where !board.lines.isEmpty: return .lines
        case .diagram where !board.objects.isEmpty: return .diagram
        default: break
        }
        if hasInk { return .ink }
        if !board.lines.isEmpty { return .lines }
        return board.objects.isEmpty && board.mathKind != .diagram ? (board.mathKind == nil ? .ink : .lines) : .diagram
    }
}
