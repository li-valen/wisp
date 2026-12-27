import CoreGraphics
import WispCanvas

/// A text that is longer than a board goes on on the next one. No line is ever cut in two or left out.
extension Drawings {
    func draw(_ command: MathCommand) {
        guard case let .text(lines, nil) = command, !lines.isEmpty else { return drawOnBoard(.math(command)) }
        for line in lines {
            if let title = titleOfNextBoard(for: line) { drawOnBoard(.math(.board(kind: .text, title: title))) }
            drawOnBoard(.math(.text([line])))
        }
    }

    /// Nil as long as the board has room for the line.
    private func titleOfNextBoard(for line: TextLine) -> String? {
        // A held hint may repeat what is on the board, and that takes no room.
        guard answer.isDrawing, !answer.repeated.isRepeating, let page = answer.board.page else { return nil }
        let open = boards.first { $0.id == answer.boardID }
        let display = open.flatMap { placement().room(around: $0.frame) }?.size ?? room
        // A heading does not stand alone at the end of a sheet.
        let lines = line.kind == .heading ? [line, TextLine(.paragraph, "…"), TextLine(.paragraph, "…")] : [line]
        let longer = answer.board.applying(.text(lines))
        let isHeld = !page.isFull && (open?.room ?? BoardRoom(on: display)).fitted(to: display).holds(longer)
        return isHeld ? nil : ContinuedTitle.next(after: answer.board.title)
    }
}

private extension BoardRoom {
    func holds(_ board: LiveBoard) -> Bool {
        guard case let .text(page) = SheetLayout.layout(board, preferring: usual, upTo: most) else { return true }
        return page.isReadable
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
