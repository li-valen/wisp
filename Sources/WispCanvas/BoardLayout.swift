import CoreGraphics

/// Turns a board into geometry. A pure function of its input, so it can run off the main thread and its result can be cached.
///
/// Every kind keeps the same promises: nodes never overlap, everything is inside the bounds, lines end on the borders of
/// their nodes and pass through no other node, and labels are clear of lines. Nodes keep their order as a board streams in.
public enum BoardLayout {
    /// The size of a text at scale 1, wrapped to at most the given width, without padding.
    ///
    /// Nodes are measured with their own kind. Labels of lines, groups and charts are measured as `.note`, column titles
    /// as `.start` and column items as `.step`, so draw them in those styles. Called once for each text, never kept.
    public typealias Measure = (String, NodeKind, CGFloat) -> CGSize

    /// The board's title is not measured: it gets one line of this height, as wide as the board, before scaling.
    public static let titleHeight: CGFloat = 30
}

/// The parts of the board's area: a line for the title, and the rest for the content.
struct Page {
    let title: LaidOutBoard.Label?
    let area: CGRect

    init(size: CGSize, title text: String) {
        guard size.width.isFinite, size.height.isFinite, size.width >= 1, size.height >= 1 else {
            title = nil
            area = .zero
            return
        }
        let margin = min(24, min(size.width, size.height) * 0.06)
        let inner = CGRect(origin: .zero, size: size).insetBy(dx: margin, dy: margin)
        guard !text.isEmpty else {
            title = nil
            area = inner
            return
        }
        let height = min(BoardLayout.titleHeight, inner.height * 0.2)
        let bands = inner.divided(atDistance: height, from: .minYEdge)
        title = LaidOutBoard.Label(text: text, frame: bands.slice)
        area = bands.remainder.divided(atDistance: height * 0.5, from: .minYEdge).remainder
    }
}
