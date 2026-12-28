import WispCanvas
import WispVisuals

/// What a question brings along while a text is open. It goes to Claude as one text, however many sheets it is on.
enum TextNote {
    /// Said when only the beginning of a text goes along.
    static let missing = "That is only its beginning, because the question does not seem to be about it. If it is, have them point at it and ask again."

    /// A shorter text always goes along whole. It costs next to nothing, and the question may be about it all the same.
    private static let shortest = 800
    private static let linesOfBeginning = 2, longestLine = 160

    static func isShort(_ text: LiveVisual) -> Bool { (text.page?.lines ?? []).reduce(0) { $0 + $1.content.text.utf8.count } <= shortest }

    /// - Parameters:
    ///   - staying: All boards that are open, this one included.
    ///   - isAbout: Whether anything says that the question is about this one.
    ///   - step: Where the person left the movement on it.
    static func note(for board: OpenBoard, among staying: [OpenBoard], isAbout: Bool, leftAt step: Int? = nil) -> String {
        let sheets = ContinuedText.sheets(of: board, among: staying)
        let others = staying.filter { other in !sheets.contains { $0.id == other.id } && !isLaterSheet(other, among: staying) }.map(\.board.title)
        let whole = ContinuedText.whole(sheets)
        guard !isAbout, let page = whole.page, !isShort(whole) else {
            return BoardText.note(for: whole, besides: others, leftAt: step)
        }
        let beginning = whole.writing(TextPage(lines: Array(page.lines.prefix(linesOfBeginning))))
        return BoardText.note(as: BoardText.lines(of: beginning).map(shortened), ways: missing + " " + BoardText.buttons, besides: others)
    }

    /// Its first sheet stands for all of the text.
    private static func isLaterSheet(_ board: OpenBoard, among all: [OpenBoard]) -> Bool {
        board.isText && all.contains { $0.id == board.continues && $0.isText }
    }

    private static func shortened(_ line: String) -> String { line.count > longestLine ? line.prefix(longestLine) + "…\"" : line }
}

extension Drawings {
    /// Whether the last answer wrote on this board, on another sheet of its text, or on the board beside it.
    func wasJustWritten(_ board: OpenBoard) -> Bool {
        ContinuedText.sheets(of: board, among: boards).contains { $0.id == answer.drawnID || $0.id == answer.linked.other }
    }
}
