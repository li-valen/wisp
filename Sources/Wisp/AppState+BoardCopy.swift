import WispCanvas
import WispCore

/// Copying a board when somebody asks for it. A board of text gives its text, and every other one a picture, as the button above it does.
extension AppState {
    private static let copied = "Copied."

    /// "Copy that board", "copy the reply". Nil when no board is meant, and in doubt: what was on the clipboard before is gone afterwards.
    func boardCopyAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard let wish = CopyWords.wish(in: sentence.text), !sentence.isAboutScreen, let board = sentence.board ?? lastBoard(for: wish) else { return nil }
        guard board.isText else { return wish == .board || wish == .that ? copyPicture(of: board, answering: sentence.text) : nil }
        let sheets = ContinuedText.sheets(of: board, among: drawings.boards)
        if case let .code(code) = wish { return copy(code, of: sheets) }
        return .says(copyText(of: sheets) ?? Self.copied)
    }

    /// Without pointing, "the board" is any board. "That", "the reply" and "my email" can be on the screen just as well, so they need a text
    /// that the last answer wrote.
    private func lastBoard(for wish: CopyWords.Wish) -> OpenBoard? { wish == .board ? drawings.boards.last : drawings.newText }

    /// Puts all of a text on the clipboard. Returns what went wrong or is missing.
    func copyText(of sheets: [some TextSheet]) -> String? { copy(ContinuedText.page(of: sheets).plainText, from: sheets) }

    /// Says how much it was, unless that was asked for: in a terminal two commands are not the same as one.
    private func copy(_ code: CopyWords.Code, of sheets: [OpenBoard]) -> OwnAnswer? {
        let page = ContinuedText.page(of: sheets), cards = page.cards
        guard let last = cards.last else { return nil }
        let (text, words) = switch code {
        case .last: (last, Self.copied)
        case .lastLine: (page.lastLineOfCode ?? last, Self.copied)
        case .one: (last, cards.count == 1 ? Self.copied : "Copied the last one.")
        case .all: (cards.joined(separator: "\n"), cards.count == 1 ? Self.copied : cards.count == 2 ? "Copied both." : "Copied all \(cards.count).")
        }
        return .says(copy(text, from: sheets) ?? words)
    }

    private func copy(_ text: String, from sheets: [some TextSheet]) -> String? {
        guard clipboard.write(text) else { return LaTeXCopy.notWritten.words }
        sheets.forEach { shelf.hold($0.id) }
        let lost = sheets.reduce(0) { $0 + $1.lostLines }
        return lost == 0 ? nil : "\(lost == 1 ? "One line" : "\(lost) lines") did not come through. The rest is copied."
    }

    /// Drawing it takes a tenth of a second, which would stop everything that moves.
    private func copyPicture(of board: OpenBoard, answering question: String) -> OwnAnswer {
        cancel()
        run { [self] in try await tell(await export(board, .copy) ?? Self.copied, answering: question) }
        return .done
    }
}

extension Drawings {
    /// The board of text that the last answer wrote on, while it is open.
    var newText: OpenBoard? { boards.last { ($0.id == answer.drawnID || $0.id == answer.linked.other) && $0.isText } }
}
