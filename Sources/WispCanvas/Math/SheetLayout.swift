import CoreGraphics
import WispMath

/// Any board with a place for everything on it: one of the engine's, lines of math, a diagram, a plane, or text.
public enum LaidOutSheet: Equatable, Sendable {
    case ink(LaidOutBoard)
    case lines(LaidOutMathBoard)
    case diagram(LaidOutDiagram)
    case plane(LaidOutPlane)
    case text(LaidOutText)

    public var size: CGSize {
        switch self {
        case let .ink(board): return board.size
        case let .lines(board): return board.size
        case let .diagram(board): return board.size
        case let .plane(board): return board.size
        case let .text(board): return board.size
        }
    }

    /// The board while it streams in. Things stay where they are, and the paper grows with them.
    public func growing() -> LaidOutSheet {
        switch self {
        case let .ink(board): return .ink(board.growing())
        case let .lines(board): return .lines(board.growing())
        case let .diagram(board): return .diagram(board.growing())
        case .plane: return self  // has its final size from the start
        case let .text(board): return .text(board.growing())
        }
    }

    /// The board when the reply is over: as large as its room allows, on paper that is then cut down to it.
    public func settled() -> LaidOutSheet {
        switch self {
        case let .ink(board): return .ink(board.settled())
        case let .lines(board): return .lines(board.settled())
        case let .diagram(board): return .diagram(board.settled())
        case .plane: return self
        case let .text(board): return .text(board.growing())
        }
    }

    /// What VoiceOver says for the whole board, with formulas as they are read.
    var spokenSummary: String {
        switch self {
        case let .ink(board): return MathText.spoken(LabelVoice.unmarked(board.spokenSummary))
        case let .lines(board): return board.spokenSummary
        case let .diagram(board): return board.spokenSummary
        case let .plane(board): return board.spokenSummary
        case let .text(board): return board.spokenSummary
        }
    }
}

/// Lays out any board. A pure function of its input, so it can run off the main thread.
public enum SheetLayout {
    /// One of everything that a first board would have to wait for: the math font and its large signs, and the serif of titles,
    /// notes and labels.
    private static let sample = [
        "@board math \"Is $T$ onto?\"", #"@math "A = \begin{pmatrix} a & b \\ c & d \end{pmatrix} \xrightarrow{f} \sum_{i=1}^{n} \frac{\alpha_i}{2}" "so $x \in \mathcal{B}$""#,
        "@math \"= 0\" \"zero\"", "@focus 1",
    ].joined(separator: "\n")

    /// Loads all fonts in the background, so that no board waits for them. Call it once, when the app starts. It takes some 30
    /// milliseconds there, and next to nothing when it is called again.
    public static func warmUp() async {
        await MathRenderer.warmUp()
        await Task.detached(priority: .userInitiated) {
            var splitter = ReplySplitter()
            let board = (splitter.feed(sample) + splitter.finish()).reduce(LiveBoard()) { $0.applying($1) }
            guard case let .lines(laidOut) = layout(board, in: CGSize(width: 900, height: 560)).settled() else { return }
            _ = laidOut.elements(.light)
            _ = LabelText("a $b$", type: .node(.step), width: 200)
            TextPageLayout.warmUp()
        }.value
    }

    public static func layout(_ board: LiveBoard, in size: CGSize) -> LaidOutSheet { layout(board, preferring: size, upTo: size) }

    /// `room` is what the screen can spare for a board that would be too small to read in the preferred size.
    public static func layout(_ board: LiveBoard, preferring size: CGSize, upTo room: CGSize) -> LaidOutSheet {
        let most = CGSize(width: max(size.width, room.width), height: max(size.height, room.height))
        let math = board.math.titled(board.title)
        switch board.content {
        case .ink:
            // The engine draws the title of a math board that has nothing on it yet.
            let ink = board.math.kind == nil ? board.ink : Board(title: board.title)
            return .ink(BoardLayout.layout(LabelVoice.united(ink), preferring: size, upTo: room))
        case .lines:
            return .lines(roomiest(size, most, isReadable: { $0.em >= MathBoardLayout.readableSize }) { MathBoardLayout.layout(math, in: $0) })
        case .diagram:
            return .diagram(roomiest(size, most, isReadable: { $0.scale >= DiagramMetrics.readableScale }) { DiagramLayout.layout(math, in: $0) })
        case .plane:
            return .plane(roomiest(size, most, isReadable: \.isReadable) { PlaneLayout.layout(math, in: $0) })
        case .text:
            // Longer lines would be harder to read, so paper with text only gets longer.
            return .text(TextPageLayout.layout(math, in: CGSize(width: min(size.width, TextPageLayout.widest), height: most.height)))
        }
    }

    /// The preferred size when that is enough, or else all the room there is.
    private static func roomiest<Laid>(_ size: CGSize, _ most: CGSize, isReadable: (Laid) -> Bool, _ layout: (CGSize) -> Laid) -> Laid {
        let first = layout(size)
        return isReadable(first) || size == most ? first : layout(most)
    }
}
