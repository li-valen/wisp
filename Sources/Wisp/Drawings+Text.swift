import CoreGraphics
import Foundation
import WispCanvas
import WispVisuals

/// Writing on boards of text. What has no room goes on on the next sheet, so no line is ever cut in two or left out.
///
/// The lines of a text are counted through, and a number finds its line whichever sheet that is on. Claude gets all of it as one text.
extension Drawings {
    /// The boards that belong to the one that an answer draws on.
    struct Linked {
        /// The sheet whose text goes on there.
        var continues: OpenBoard.ID?
        /// The other sheets that the text had before it was written anew.
        var spare: [OpenBoard] = []
        /// The board beside it, when an answer draws and writes, see `findPlace(for:)`.
        var other: OpenBoard.ID?
    }

    func draw(_ command: MathCommand) {
        openClosedText(for: command)
        guard case let .text(lines, number) = command, answer.isDrawing, answer.closed != .subject, findPlace(for: .math(command)) else {
            return drawOnBoard(.math(command))
        }
        guard let number else { return lines.forEach { write($0, at: nil) } }
        if let line = lines.first { write(line, at: number) } else { takeAway(number) }
    }

    private var sheetAtHand: OpenBoard? { boards.first { $0.id == answer.boardID } }

    /// All sheets of the text at hand that are open.
    var sheetsAtHand: [OpenBoard] { sheetAtHand.map { ContinuedText.sheets(of: $0, among: boards) } ?? [] }
    /// Those that are open when another one begins.
    var sheetsBefore: [OpenBoard] { boards.first { $0.id == answer.linked.continues }.map { ContinuedText.sheets(of: $0, among: boards) } ?? [] }

    // MARK: - Lines

    /// - Parameter number: The line that this one takes the place of. One that is not there yet is a new line, as without a number.
    private func write(_ line: TextLine, at number: Int?) {
        guard !isRepeated(line, number) else { return }
        beginAnew()
        let number = number ?? lastNumber + 1
        if let sheet = sheet(for: number) { turn(to: sheet) }
        lay(answer.board.math.page.putting(line, at: number))
    }

    /// A held hint may repeat what is there, on any of the sheets.
    private func isRepeated(_ line: TextLine, _ number: Int?) -> Bool {
        guard answer.repeated.isLookedFor else { return false }
        let piece = VisualPiece.math(.text([line], number: number))
        if answer.repeated.adding(piece, to: answer.board).0.isRepeating {
            drawOnBoard(piece)
            return true
        }
        return sheetsAtHand.contains { $0.page?.lines.contains { $0.content == line } == true }
    }

    /// Nothing yet of a text that is written again, whatever is still on the screen.
    private var lastNumber: Int {
        let before = boards.first { $0.id == answer.linked.continues }?.page
        let last = answer.board.hasContent ? sheetsAtHand.last?.page : nil
        return [before, last, answer.board.math.page].compactMap { $0?.lines.last?.number }.max() ?? 0
    }

    /// The sheet with this line on it, or the one where a new line with this number belongs.
    private func sheet(for number: Int) -> OpenBoard? {
        guard answer.board.hasContent else { return nil }
        let sheets = sheetsAtHand
        return sheets.last { ($0.page?.lines.first?.number ?? 0) <= number } ?? sheets.first
    }

    private func takeAway(_ number: Int) {
        guard let sheet = sheet(for: number), sheet.page?.has(number) == true else { return drawOnBoard(.math(.text([], number: number))) }
        turn(to: sheet)
        let page = answer.board.math.page.without(number)
        guard page.isEmpty else { return lay(page) }
        // An empty sheet takes what is on the next one, or goes.
        if let next = boards.first(where: { $0.continues == sheet.id && $0.isText }), let text = next.page {
            boards = boards.map { $0.continues == next.id ? $0.continuing(sheet.id) : $0 }
            leave(next)
            lay(text)
        } else if let before = boards.first(where: { $0.id == sheet.continues }) {
            turn(to: before)
            leave(sheet)
        } else {
            answer.board = answer.board.writing(page)
        }
    }

    // MARK: - Sheets

    /// Puts a page on the sheet at hand, and what has no room there on the next one.
    private func lay(_ page: TextPage) {
        let (kept, rest) = page.split(at: linesWithRoom(on: page))
        answer.hasDrawn = true
        if kept != answer.board.math.page {
            answer.repeated = RepeatedLines(isLookedFor: answer.repeated.isLookedFor)
            answer.board = answer.board.writing(kept)
            // One that was closed is still kept up to date, because the user may ask to see more of it.
            if answer.closed == nil, !waitsForMore { bringsText() }
        }
        guard !rest.isEmpty else { return }
        if answer.textSince != nil, answer.boardID == nil { bringsText() }  // the next sheet goes beside this one
        turnToNextSheet()
        lay(TextPage(lines: rest.lines + answer.board.math.page.lines))
    }

    /// How long a text may keep its paper waiting, in seconds. Claude writes a short one in less, and then it opens as large as it is, where it is least in the
    /// way. A longer one opens with room to grow. While there are marks to look at it can take its time, and then it never has to grow and move.
    private var patienceForText: TimeInterval { screens.hasMarks ? 3 : 0.6 }

    /// Whether a text that nobody can see yet is given a moment to be whole.
    private var waitsForMore: Bool {
        guard isTold, answer.boardID == nil, answer.linked.continues == nil, !answer.isGrowing else { return false }
        if let since = answer.textSince { return now().timeIntervalSince(since) < patienceForText }
        answer.textSince = now()
        Task { [weak self, id = answer.id, patience = patienceForText] in
            // Nothing cancels this. By then it may be open, or never come.
            do { try await Task.sleep(for: .seconds(patience + 0.02)) } catch { return }
            if let self, answer.id == id, answer.textSince != nil { bringsText() }
        }
        return true
    }

    /// Shows the text at hand.
    private func bringsText(isWhole: Bool = false) {
        answer.textSince = nil
        showsNow()
        show(answer.board, isDone: isWhole)
    }

    /// Something else comes now, so a text that has waited for more is all here.
    func textEnds() { if answer.textSince != nil, answer.boardID == nil { bringsText(isWhole: true) } }

    private func linesWithRoom(on page: TextPage) -> Int {
        let open = sheetAtHand
        let display = open.flatMap { placement().room(around: $0.frame) }?.size ?? room
        let room = (open?.room ?? BoardRoom(on: display)).fitted(to: display)
        func holds(_ page: TextPage) -> Bool { page.lines.count <= TextLimits.lines && room.holds(answer.board.writing(page)) }
        let all = page.lines.count
        // A heading does not stand alone at the end of a sheet: there has to be room for more, and the rest is not on the next one.
        let isHeadingLast = page.lines.last?.content.kind == .heading
        let goesOn = open.map { sheet in boards.contains { $0.continues == sheet.id && $0.isText } } ?? false
        if !(isHeadingLast && goesOn), holds(isHeadingLast ? page.withRoomForMore : page) { return all }
        let count = (1 ..< max(all, 2)).reversed().first { holds(page.split(at: $0).kept) } ?? 1
        return (1 ... count).reversed().first { page.lines[$0 - 1].content.kind != .heading } ?? count
    }

    /// The one that is there, or one that the text had before it was written anew, in its old place, or a new one.
    private func turnToNextSheet() {
        let (before, other) = (sheetAtHand?.id, answer.linked.other)
        if let before, let next = boards.first(where: { $0.continues == before && $0.isText }) { return turn(to: next) }
        if let before, let old = answer.linked.spare.first?.continuing(before) {
            answer.linked.spare = Array(answer.linked.spare.dropFirst())
            boards += [old]
            turn(to: old)
            (answer.board, answer.lostLines) = (LiveVisual().after(answer.words).applying(.math(.board(kind: .text, title: old.board.title))), 0)
        } else {
            let title = ContinuedText.title(after: answer.board.title, besides: boards.map(\.board.title))
            drawOnBoard(.math(.board(kind: .text, title: title)))
        }
        (answer.linked.continues, answer.linked.other) = (before, other)
    }

    /// A text that is written again from its beginning may not need its other sheets any more. The first line takes them away, and they
    /// come back when it gets as long.
    private func beginAnew() {
        guard answer.closed == nil, !answer.board.hasContent, !answer.repeated.isLookedFor, let first = sheetAtHand else { return }
        let later = Array(sheetsAtHand.drop { $0.id != first.id }.dropFirst())
        guard !later.isEmpty else { return }
        later.forEach(leave)
        answer.linked.spare = later.filter { !$0.isPinned }
    }

    /// Takes a sheet out of its text. It is a board of its own then: on the shelf, and also on the screen if it is pinned.
    private func leave(_ sheet: OpenBoard) {
        let alone = sheet.continuing(nil)
        boards = sheet.isPinned ? boards.map { $0.id == sheet.id ? alone : $0 } : boards.filter { $0.id != sheet.id }
        answer.changed = answer.changed.filter { $0.id != sheet.id } + [alone]
    }

    /// Goes on with another board that is open.
    func turn(to board: OpenBoard) {
        guard board.id != answer.boardID else { return }
        // Lines that were lost before anything was drawn count for the board that is drawn next.
        let lost = answer.hasUnsettledBoard ? 0 : lostLines - (sheetAtHand?.lostLines ?? 0)
        settleBoard()
        (answer.board, answer.boardID, answer.linked.continues) = (board.board.after(answer.words), board.id, board.continues)
        answer.lostLines = 0
        answer.lostLines = board.lostLines - lostLines + max(lost, 0)
    }
}

private extension BoardRoom {
    func holds(_ board: LiveVisual) -> Bool {
        guard case let .text(page) = SheetLayout.layout(board.sheet, preferring: usual, upTo: most) else { return true }
        return page.isReadable
    }
}

private extension TextPage {
    func has(_ number: Int) -> Bool { lines.contains { $0.number == number } }

    func split(at count: Int) -> (kept: TextPage, rest: TextPage) {
        (TextPage(lines: Array(lines.prefix(count))), TextPage(lines: Array(lines.dropFirst(count))))
    }

    var withRoomForMore: TextPage {
        let last = lines.last?.number ?? 0
        return (1 ... 2).reduce(self) { $0.putting(TextLine(.paragraph, "…"), at: last + $1) }
    }
}
