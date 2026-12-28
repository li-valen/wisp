import Foundation
import WispCanvas
import WispCore
import WispMath
import WispVisuals

/// Boards as entries on the shelf, and back.
extension ShelfEntry {
    init(_ open: OpenBoard, date: Date = .now) {
        self.init(
            id: open.id, title: MathText.spoken(open.board.title), kind: BoardLines.kind(of: open.board), date: date, isPinned: open.isPinned,
            lines: BoardLines.lines(of: open.board), lostLines: open.lostLines, continues: open.continues
        )
    }

    /// Reads the lines the way an answer is read. The board has nothing on it when they were tampered with.
    var board: LiveVisual {
        var splitter = AnswerSplitter()
        return (splitter.feed(lines.joined(separator: "\n") + "\n") + splitter.finish()).reduce(LiveVisual()) { $0.applying($1) }.finished()
    }

    /// The same drawing, whatever happened to it otherwise.
    func isSameDrawing(as other: ShelfEntry) -> Bool { lines == other.lines && title == other.title }

    func dated(_ date: Date) -> ShelfEntry {
        ShelfEntry(id: id, title: title, kind: kind, date: date, isPinned: isPinned, lines: lines, lostLines: lostLines, continues: continues)
    }

    func pinned(_ isPinned: Bool) -> ShelfEntry {
        ShelfEntry(id: id, title: title, kind: kind, date: date, isPinned: isPinned, lines: lines, lostLines: lostLines, continues: continues)
    }
}

/// A board as the draw lines that make exactly the same one again.
///
/// `BoardText` writes them for Claude, who does not need to know in what order things arrived. The layout does: the label of a map
/// goes to the side that was free when the map came. So here each map follows the objects that were there before it.
enum BoardLines {
    static func lines(of board: LiveVisual) -> [String] {
        if let stage = board.stage { return StageText.lines(of: stage) }
        let ink = BoardText.lines(of: board.ink)
        guard board.hasMath || board.math.kind != nil else { return ink }
        let math = MathParts(board.math)
        let title = board.math.kind == nil ? ink[0] : math.title
        guard board.ink.hasContent else { return [title] + math.body + math.focus }
        // Claude put both on one board. Only one is shown, but which one depends on all of it.
        let hasFocus = board.ink.focusedID != nil
        return [title] + ink.dropFirst().dropLast(hasFocus ? 1 : 0) + math.body + (math.focus.isEmpty && hasFocus ? ink.suffix(1) : math.focus)
    }

    /// What it is called on the shelf.
    static func kind(of board: LiveVisual) -> String {
        if let stage = board.stage { return stage.kind.rawValue }
        if let kind = board.math.kind { return kind.rawValue }
        guard board.hasMath, !board.ink.hasContent else { return board.ink.kind.rawValue }
        if !board.math.lines.isEmpty { return MathBoardKind.math.rawValue }
        if board.page != nil { return MathBoardKind.text.rawValue }
        return (board.math.plane.matrix == nil ? MathBoardKind.diagram : .plane).rawValue
    }

    /// The draw lines of a math board, taken apart.
    private struct MathParts {
        let title: String
        let body: [String]
        let focus: [String]

        init(_ board: MathBoard) {
            var rest = board.drawLines[...]
            func take(_ count: Int) -> [String] {
                defer { rest = rest.dropFirst(count) }
                return Array(rest.prefix(count))
            }
            title = take(1)[0]
            let (lines, objects) = (take(board.lines.count), take(board.objects.count))
            let maps = zip(board.drawableMaps, take(board.drawableMaps.count)).map { (before: $0.objectsBefore ?? objects.count, line: $1) }
            let faces = take(board.drawableFaces.count)
            let woven = (0 ... objects.count).flatMap { count in
                maps.filter { min($0.before, objects.count) == count }.map(\.line) + objects.dropFirst(count).prefix(1)
            }
            let plane = take(board.plane.vectors.count + (board.plane.matrix == nil ? 0 : 1)), page = take(board.page.lines.count)
            (body, focus) = (lines + woven + faces + plane + page, Array(rest))
        }
    }
}
