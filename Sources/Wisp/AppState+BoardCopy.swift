import WispCanvas
import WispCore

/// Copying a board when somebody asks for it. A board of text gives its text, and every other one a picture, as the button above it does.
extension AppState {
    private static let copied = "Copied."

    /// "Copy that board", "copy the reply". Nil when no board is meant.
    func boardCopyAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard let wish = CopyWords.wish(in: sentence.text), !sentence.isAboutScreen, let board = board(for: wish, pointingAt: sentence.board) else { return nil }
        guard board.board.page != nil else { return copyPicture(of: board, answering: sentence.text) }
        return .says(copyText(of: ContinuedTitle.parts(of: board, among: drawings.boards), isOnlyCode: wish == .code) ?? Self.copied)
    }

    /// The one that is pointed at comes first. "The board" is any board, and "the reply" only one with text. "That" can be on the screen just
    /// as well, so without pointing it needs a text that the last answer wrote.
    private func board(for wish: CopyWords.Wish, pointingAt pointed: OpenBoard?) -> OpenBoard? {
        let all = drawings.boards.filter { $0.id != pointed?.id } + [pointed].compactMap { $0 }
        switch wish {
        case .board: return all.last
        case .text: return all.last { $0.board.page != nil }
        case .code: return all.last { $0.board.page?.code != nil }
        case .that: return pointed?.board.page != nil ? pointed : drawings.newText
        }
    }

    /// Puts what is written on these boards on the clipboard. Returns what went wrong or is missing.
    func copyText(of boards: [OpenBoard], isOnlyCode: Bool = false) -> String? {
        let texts = boards.compactMap(\.board.page).compactMap { isOnlyCode ? $0.code : $0.plainText }
        guard clipboard.write(texts.joined(separator: isOnlyCode ? "\n" : "\n\n")) else { return LaTeXCopy.notWritten.words }
        boards.forEach { shelf.hold($0.id) }
        let lost = boards.reduce(0) { $0 + $1.lostLines }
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
    /// The board that the last answer wrote on, while it is open.
    var newText: OpenBoard? { boards.last { $0.id == answer.drawnID && $0.board.page != nil } }
}
