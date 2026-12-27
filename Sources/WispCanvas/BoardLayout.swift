import CoreGraphics

/// Turns a board into geometry. A pure function of its input, so it can run off the main thread and its result can be cached.
///
/// Every kind keeps the same promises: nodes never overlap, everything is inside the bounds, lines end on the borders of
/// their nodes and pass through no other node, and labels are clear of lines. Nodes keep their order as a board streams in.
public enum BoardLayout {
    /// The size of a text at scale 1, wrapped to at most the given width, without padding.
    ///
    /// Nodes are measured with their own kind, column items as `.step`, and labels of lines, groups and charts as `.note`.
    /// Column titles and the values of bars are measured as `.note` and get `headingScale` times that. Never kept.
    public typealias Measure = (String, NodeKind, CGFloat) -> CGSize

    /// The board's title is not measured: it gets one line of this height, as wide as the board, before scaling.
    public static let titleHeight: CGFloat = 37

    public static func layout(_ board: Board, in size: CGSize, measure: Measure) -> LaidOutBoard {
        let page = Page(size: size, title: board.title)
        guard !page.area.isEmpty, let kind = visibleKind(of: board) else {
            return LaidOutBoard(
                kind: board.kind, size: size, scale: 1, title: page.title, drawing: Drawing(), focusedID: board.focusedID
            )
        }
        let drawing = drawing(of: board, as: kind, area: page.area.size, measure: measure)
        let placement = drawing.placement(in: page.area)
        return LaidOutBoard(
            kind: kind, size: size, scale: placement.scale, title: page.title, drawing: drawing.placed(by: placement),
            focusedID: board.focusedID
        )
    }

    /// The board's own kind, or one that suits its content when that kind has nothing to show. Nil without content.
    private static func visibleKind(of board: Board) -> BoardKind? {
        let hasContent: Bool
        switch board.kind {
        case .flow, .tree, .cycle, .timeline: hasContent = !board.nodes.isEmpty
        case .compare: hasContent = !board.columns.isEmpty
        case .chart: hasContent = !board.bars.isEmpty || !board.dots.isEmpty
        }
        if hasContent { return board.kind }
        if !board.nodes.isEmpty { return .flow }
        if !board.columns.isEmpty { return .compare }
        return board.bars.isEmpty && board.dots.isEmpty ? nil : .chart
    }

    private static func drawing(of board: Board, as kind: BoardKind, area: CGSize, measure: Measure) -> Drawing {
        switch kind {
        case .flow, .tree: return layeredDrawing(of: board, isTree: kind == .tree, area: area, measure: measure)
        case .cycle: return cycleDrawing(of: board, area: area, measure: measure)
        case .timeline: return readable(in: area) { timelineDrawing(of: board, area: area, isCompact: $0, measure: measure) }
        case .compare: return columnsDrawing(of: board.columns, area: area, measure: measure)
        case .chart: return chartDrawing(of: board, area: area, measure: measure)
        }
    }
}

private extension BoardLayout {
    /// A ring, or a flow with a line back to its start when a ring of so many nodes would be too small to read.
    static func cycleDrawing(of board: Board, area: CGSize, measure: Measure) -> Drawing {
        var ring = ringDrawing(of: board, area: area, isCompact: false, measure: measure)
        let isClose = fit(ring, in: area) > readableScale * 0.7
        if isClose { ring = readable(in: area) { $0 ? ringDrawing(of: board, area: area, isCompact: true, measure: measure) : ring } }
        guard fit(ring, in: area) < readableScale else { return ring }
        let flow = layeredDrawing(of: board, isTree: false, area: area, measure: measure)
        return fit(flow, in: area) > fit(ring, in: area) ? flow : ring
    }
}

/// The parts of the board's area: a line for the title, and the rest for the content.
struct Page {
    /// Room under the title for its underline and some air, as a part of its height.
    static let titleGap: CGFloat = 0.6

    let title: LaidOutBoard.Label?
    let area: CGRect

    /// Enough for the highlight around a node at the edge, with air left over.
    static func margin(for size: CGSize) -> CGFloat { min(28, min(size.width, size.height) * 0.06) }

    init(size: CGSize, title text: String) {
        guard size.width.isFinite, size.height.isFinite, size.width >= 1, size.height >= 1 else {
            title = nil
            area = .zero
            return
        }
        let margin = Self.margin(for: size)
        let inner = CGRect(origin: .zero, size: size).insetBy(dx: margin, dy: margin)
        guard !text.isEmpty else {
            title = nil
            area = inner
            return
        }
        let height = min(BoardLayout.titleHeight, inner.height * 0.2)
        let bands = inner.divided(atDistance: height, from: .minYEdge)
        title = LaidOutBoard.Label(text: text, frame: bands.slice)
        area = bands.remainder.divided(atDistance: height * Self.titleGap, from: .minYEdge).remainder
    }
}
