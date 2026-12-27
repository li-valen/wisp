import WispCore

/// "Keep that there" and "clear that", and what Claude is told about its own marks.
extension AppState {
    static let wordsForKeeping = "It stays until you press Escape."

    /// Nil without marks, and when "that" is a board or something that was circled on a screen. Claude then gets the sentence.
    func marksAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard drawings.hasAnyMarks, !sentence.isAboutScreen, let wish = MarkWords.wish(in: sentence.text) else { return nil }
        switch wish {
        case .keep:
            return sentence.board == nil && drawings.keepMarks() ? .says(Self.wordsForKeeping) : nil
        case .clear(.marks): break
        case .clear(.everything): drawings.closeLooseBoards()
        case .clear(.that):
            let board = drawings.lastLooseBoard
            guard sentence.board == nil, board == nil || drawings.screens.hasMarks else { return nil }
            if let board { drawings.close(board.id) }
        }
        drawings.wipeMarks()
        cancel()
        return .done
    }

    /// "Do it for me" wants no place from before, whether or not something was shown for it, and a check of a proof looks with fresh eyes.
    func marksNote(for question: String, check: String?, on screens: [CapturedScreen]) -> String? {
        check == nil && HandoverWords.scope(of: question, after: .offered) == nil ? drawings.keeper.note(on: screens) : nil
    }
}
