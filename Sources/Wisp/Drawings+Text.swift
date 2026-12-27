import CoreGraphics
import WispCanvas

/// Writing on boards of text. What has no room goes on on the next sheet, so no line is ever cut in two or left out.
///
/// The lines of a text are counted through, and a number finds its line whichever sheet that is on. Claude gets all of it as one text.
extension Drawings {
    func draw(_ command: MathCommand) {
        guard case let .text(lines, number) = command, answer.isDrawing, answer.closed != .subject, findPlace(for: .math(command)) else {
            return drawOnBoard(.math(command))
        }
        guard let number else { return lines.forEach { write($0, at: nil) } }
        if let line = lines.first { write(line, at: number) } else { takeAway(number) }
    }

    private var sheetAtHand: OpenBoard? { boards.first { $0.id == answer.boardID } }

    /// All sheets of the text at hand that are open.
    var sheetsAtHand: [OpenBoard] { sheetAtHand.map { ContinuedText.sheets(of: $0, among: boards) } ?? [] }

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
        let piece = ReplyPiece.math(.text([line], number: number))
        if answer.repeated.adding(piece, to: answer.board).0.isRepeating {
            drawOnBoard(piece)
            return true
        }
        return sheetsAtHand.contains { $0.page?.lines.contains { $0.content == line } == true }
    }

    /// Nothing yet of a text that is written again, whatever is still on the screen.
    private var lastNumber: Int {
        let before = boards.first { $0.id == answer.continues }?.page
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
            if answer.closed == nil { show(answer.board, isDone: false) }
        }
        guard !rest.isEmpty else { return }
        turnToNextSheet()
        lay(TextPage(lines: rest.lines + answer.board.math.page.lines))
    }

    private func linesWithRoom(on page: TextPage) -> Int {
        let open = sheetAtHand
        let display = open.flatMap { placement().room(around: $0.frame) }?.size ?? room
        let room = (open?.room ?? BoardRoom(on: display)).fitted(to: display)
        func holds(_ page: TextPage) -> Bool { page.lines.count <= TextLimits.lines && room.holds(answer.board.writing(page)) }
        let all = page.lines.count
        // A heading does not stand alone at the end of a sheet, so there has to be room for more.
        let isHeadingLast = page.lines.last?.content.kind == .heading
        if holds(isHeadingLast ? page.withRoomForMore : page) { return all }
        let count = (1 ..< max(all, 2)).reversed().first { holds(page.split(at: $0).kept) } ?? 1
        return (1 ... count).reversed().first { page.lines[$0 - 1].content.kind != .heading } ?? count
    }

    /// The one that is there, or one that the text had before it was written anew, in its old place, or a new one.
    private func turnToNextSheet() {
        let (before, other) = (sheetAtHand?.id, answer.other)
        if let before, let next = boards.first(where: { $0.continues == before && $0.isText }) { return turn(to: next) }
        if let before, let old = answer.spare.first?.continuing(before) {
            answer.spare = Array(answer.spare.dropFirst())
            boards += [old]
            turn(to: old)
            (answer.board, answer.lostLines) = (LiveBoard().applying(.board(kind: .text, title: old.board.title)), 0)
        } else {
            let title = ContinuedText.title(after: answer.board.title, besides: boards.map(\.board.title))
            drawOnBoard(.math(.board(kind: .text, title: title)))
        }
        (answer.continues, answer.other) = (before, other)
    }

    /// A text that is written again from its beginning may not need its other sheets any more. The first line takes them away, and they
    /// come back when it gets as long.
    private func beginAnew() {
        guard answer.closed == nil, !answer.board.hasContent, !answer.repeated.isLookedFor, let first = sheetAtHand else { return }
        let later = Array(sheetsAtHand.drop { $0.id != first.id }.dropFirst())
        guard !later.isEmpty else { return }
        later.forEach(leave)
        answer.spare = later.filter { !$0.isPinned }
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
        (answer.board, answer.boardID, answer.continues) = (board.board, board.id, board.continues)
        answer.lostLines = 0
        answer.lostLines = board.lostLines - lostLines + max(lost, 0)
    }
}

private extension BoardRoom {
    func holds(_ board: LiveBoard) -> Bool {
        guard case let .text(page) = SheetLayout.layout(board, preferring: usual, upTo: most) else { return true }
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

/// "Reply", "Reply (2)", "Reply (3)": the boards of one text.
enum ContinuedTitle {
    static func next(after title: String) -> String {
        let (name, number) = parts(of: title)
        return "\(name) (\(number + 1))"
    }

    /// The boards that `board` is a part of, in their order. Only itself when the text has room on one.
    static func parts(of board: OpenBoard, among boards: [OpenBoard]) -> [OpenBoard] {
        let (name, _) = parts(of: board.board.title)
        let texts = boards.filter { $0.board.page != nil }
        let all = sequence(first: (title: name, board: texts.last { $0.board.title == name })) { before in
            let title = next(after: before.title)
            return texts.last { $0.board.title == title }.map { (title, $0) }
        }.compactMap(\.board)
        return all.contains { $0.id == board.id } ? all : [board]
    }

    /// "Type it here" means all of a text, so Claude gets the boards that belong to it as well. Empty when there are none.
    static func note(besides board: OpenBoard, among boards: [OpenBoard]) -> String {
        parts(of: board, among: boards).filter { $0.id != board.id }.map { part in
            "\nThe same text is also on this board:\n" + BoardText.lines(of: part.board).joined(separator: "\n")
        }.joined()
    }

    private static func parts(of title: String) -> (name: String, number: Int) {
        guard let match = title.wholeMatch(of: #/(.*\S) \((\d{1,2})\)/#), let number = Int(match.output.2), number > 1 else { return (title, 1) }
        return (String(match.output.1), number)
    }
}
