import WispCanvas
import WispCore

/// Copying a board when somebody asks for it. A board of text gives its text, and every other one a picture, as the button above it does.
extension AppState {
    private static let copied = "Copied.", copiedPart = "Copied that part.", copiedWhole = "Copied the whole board."

    /// Whether there is a board that could be meant.
    var mayCopyBoard: Bool { !drawings.boards.isEmpty || recalledText != nil }

    /// "Copy that board", "copy the reply". Nil when no board is meant, and in doubt: what was on the clipboard before is gone afterwards.
    func boardCopyAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard let wish = CopyWords.wish(in: sentence.text), !sentence.isAboutScreen, let board = sentence.board ?? lastBoard(for: wish) else { return nil }
        let parts = wish == .that ? sentence.parts : []
        guard board.isText else {
            guard wish == .board || wish == .that else { return nil }
            return copyPicture(of: board, answering: sentence.text, saying: parts.isEmpty ? Self.copied : Self.copiedWhole)
        }
        let part = TextPage(lines: board.page?.lines.filter { line in parts.contains { $0.id == line.id } } ?? [])
        if !part.isEmpty { return .says(copy(part, of: board)) }
        let sheets = ContinuedText.sheets(of: board, among: drawings.boards)
        if case let .code(code) = wish { return copy(code, of: sheets) }
        return .says(copyText(of: sheets) ?? Self.copied)
    }

    /// Without pointing, "the board" is any board. "That", "the reply" and "my email" can be on the screen just as well, so they need a text
    /// that the last answer wrote or that was brought back since. The one from before a restart opens, so that they see what they got.
    private func lastBoard(for wish: CopyWords.Wish) -> OpenBoard? {
        if let text = recalledText { return openRecalled(text) }
        return wish == .board ? drawings.broughtBack ?? drawings.boards.last : drawings.shownText
    }

    /// Puts all of a text on the clipboard. Returns what went wrong or is missing.
    func copyText(of sheets: [some TextSheet]) -> String? { copy(ContinuedText.page(of: sheets).plainText, from: sheets) }

    private func copy(_ part: TextPage, of board: OpenBoard) -> String {
        guard clipboard.write(part.plainText) else { return LaTeXCopy.notWritten.words }
        shelf.hold(board.id)
        return Self.copiedPart
    }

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
        guard let missing = wordsForMissing(on: sheets) else { return nil }
        return isCutOff(sheets) ? "Copied what is there. \(missing)" : "\(missing) The rest is copied."
    }

    private func isCutOff(_ sheets: [some TextSheet]) -> Bool { sheets.contains { drawings.that.cutOff.contains($0.id) } }

    /// Nil if all of the text is there.
    func wordsForMissing(on sheets: [some TextSheet]) -> String? {
        if isCutOff(sheets) { return "The rest did not come." }
        let lost = sheets.reduce(0) { $0 + $1.lostLines }
        return lost == 0 ? nil : "\(lost == 1 ? "One line" : "\(lost) lines") did not come through."
    }

    /// Drawing it takes a tenth of a second, which would stop everything that moves.
    private func copyPicture(of board: OpenBoard, answering question: String, saying words: String) -> OwnAnswer {
        guard !isBesideTask else {
            Task { tellBeside(await export(board, .copy) ?? words) }
            return .done
        }
        cancel()
        run { [self] in try await tell(await export(board, .copy) ?? words, answering: question) }
        return .done
    }
}
