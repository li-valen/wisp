import WispCanvas
import WispCore

/// Puts math on the clipboard as LaTeX. Only the words of the question decide that, and never what is on a screen or in an answer.
extension AppState {
    /// For a typed question. The pointer is where it is now.
    func answerAboutLaTeX(to question: String) -> String? { answerAboutLaTeX(to: question, pointingAt: drawings.boardAtPointer) }

    /// Copies what Wisp drew when that was asked, at once and without Claude. Returns what to say, or nil when this is a question
    /// for Claude. Without a board that fits, that is the case too: "that" is then something on a screen. `board` is the one that
    /// the pointer was on, and the pictures for Claude would only show what lies behind it.
    func answerAboutLaTeX(to question: String, pointingAt board: OpenBoard?) -> String? {
        guard let wish = LaTeXWords.wish(in: question) else { return nil }
        let meant = drawings.boards.meant(by: wish, pointingAt: board)
        guard meant.isEmpty else { return copyLaTeX(of: meant, for: wish).words }
        if wish.mayBeNew { return nil }
        if wish.place == .board, drawings.boards.withMath.isEmpty, let newest = drawings.boards.last {
            return LaTeXCopy.noMath(on: newest.board).words
        }
        return isDrawing ? nil : LaTeXCopy.needsDrawing
    }

    /// Copies the board that Claude started for a question that asks for LaTeX. Call it when the answer is complete. Returns what
    /// to say, or nil when the question was about something else.
    func copyAnswer(to question: String) -> String? {
        guard let wish = LaTeXWords.wish(in: question), !wish.mayBeNew else {
            return LaTeXWords.isUnclearCopy(question) ? LaTeXCopy.notUnderstood.words : nil
        }
        guard let new = drawings.newBoard, let latex = new.board.latex(hasReasons: wish.hasReasons) else { return LaTeXCopy.nothing.words }
        // Someone who sees the formula on the screen does not look for what is missing on the board.
        guard new.missingLines == 0 else { return LaTeXCopy.incomplete(new).words }
        let done = drawings.hasSeveralNewBoards ? "The last board is on your clipboard." : "It's on your clipboard."
        return copy(latex.source, saying: .result(of: latex, done: done)).words
    }

    /// Copies one board or several, of which each has math.
    @discardableResult
    func copyLaTeX(of boards: [OpenBoard], for wish: LaTeXWish = LaTeXWish(.board)) -> LaTeXCopy {
        let parts = boards.compactMap { board in board.board.latex(hasReasons: wish.hasReasons).map { (board: board, latex: $0) } }
        guard let first = parts.first else { return .nothing }
        guard parts.count > 1 else {
            let done = LaTeXCopy.done(first.board, isOneOfSeveral: drawings.boards.withMath.count > 1, wantsOneFormula: wish.isOneFormula)
            return copy(first.latex.source, saying: .result(of: first.latex, done: done, lost: LaTeXCopy.lost(from: first.board)))
        }
        let sources = parts.compactMap(\.latex.display)
        return copy(sources.count == parts.count ? sources.joined(separator: "\n\n") : nil, saying: .result(ofAll: parts))
    }

    private func copy(_ source: String?, saying copy: LaTeXCopy) -> LaTeXCopy {
        guard let source else { return copy }
        return clipboard.write(source) ? copy : .notWritten
    }

    /// Says something that Wisp knows by itself.
    func tell(_ words: String, answering question: String) async throws {
        speaker.expectAnswer(to: question)
        say(words)
        try await waitForSpeechToEnd()
        phase = .idle
    }
}

extension [OpenBoard] {
    var withMath: [OpenBoard] { filter { $0.board.latexKind != nil } }

    /// The boards that someone wants as LaTeX. Empty when that is something else.
    func meant(by wish: LaTeXWish, pointingAt pointedAt: OpenBoard?) -> [OpenBoard] {
        let kinds = wish.kinds.map { $0 == .lines ? MathBoardKind.math : .diagram }
        let math = withMath
        if wish.isPointedAt, !wish.isAll, let board = math.first(where: { $0.id == pointedAt?.id }) {
            if kinds.isEmpty || wish.isOneFormula || kinds.contains(where: { $0 == board.board.latexKind }) { return [board] }
        }
        guard wish.place == .board else { return [] }
        let named = kinds.map { kind in math.filter { $0.board.latexKind == kind } }
        if wish.isAll { return kinds.isEmpty ? math : math.filter { board in named.joined().contains { $0.id == board.id } } }
        return Array((kinds.isEmpty ? math : named.first { !$0.isEmpty } ?? []).suffix(1))
    }
}

extension OpenBoard {
    /// What Claude sent for this board and what is not on it. A map between objects that are not there is not drawn either.
    var missingLines: Int { lostLines + board.math.maps.count - board.math.drawableMaps.count }
}
