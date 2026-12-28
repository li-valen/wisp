import WispCore

/// "Keep that there" and "clear that", and what Claude is told about its own marks.
extension AppState {
    static let wordsForKeeping = wordsForKeeping(isOne: true, isFixed: true)

    /// Says what will take them away, because nobody would guess that scrolling does.
    private static func wordsForKeeping(isOne: Bool, isFixed: Bool) -> String {
        "\(isOne ? "It stays" : "They stay") until you \(isFixed ? "" : "scroll there or ")press Escape."
    }

    /// Nil without marks, and when "that" is a board or something that was circled on a screen. Claude then gets the sentence.
    func marksAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard drawings.hasAnyMarks, !sentence.isAboutScreen else { return nil }
        guard !drawings.eraseMark(namedIn: sentence.text) else {
            typed.answered()
            phase = .idle  // and no more than that, because the other marks stay
            return .done
        }
        guard let wish = MarkWords.wish(in: sentence.text) else { return nil }
        // The pointer has to be somewhere, so a board under it only counts if nothing newer is marked.
        let isAboutBoard = sentence.board != nil && (sentence.isBoardCircled || !drawings.hasNewMarks)
        switch wish {
        case .keep:
            guard !isAboutBoard, drawings.keepMarks() else { return nil }
            let newest = drawings.keeper.newest.map(\.screen)
            return .says(Self.wordsForKeeping(isOne: newest.flatMap(\.shown).count == 1, isFixed: newest.allSatisfy(\.isFixed)))
        case .clear(.mark): drawings.wipeNewest()
        case .clear(.marks): drawings.wipeMarks()
        case .clear(.everything):
            drawings.closeLooseBoards()
            drawings.wipeMarks()
        case .clear(.that):
            let board = drawings.lastLooseBoard
            guard !isAboutBoard, board == nil || drawings.hasNewMarks else { return nil }
            if let board { drawings.close(board.id) }
            drawings.wipeNewest()
        }
        cancel()
        return .done
    }

    /// "Do it for me" wants no place from before, whether or not something was shown for it, and a check of a proof looks with fresh eyes.
    func marksNote(for question: String, check: String?, on screens: [CapturedScreen]) -> String? {
        check == nil && HandoverWords.scope(of: question, after: .offered) == nil ? drawings.keeper.note(on: screens) : nil
    }
}
