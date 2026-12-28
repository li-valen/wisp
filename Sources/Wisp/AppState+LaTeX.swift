import WispCanvas
import WispCore

/// Puts math on the clipboard as LaTeX. Only the words of the question decide that, and never what is on a screen or in an answer.
extension AppState {
    /// Without a board there is nothing to copy, and Claude gets every request for LaTeX, unless it could not draw the board for it.
    var mayCopyLaTeX: Bool { !drawings.boards.isEmpty || !isDrawing }

    /// Copies what Wisp drew when that was asked, at once and without Claude. Returns what to say, or nil when this is a question
    /// for Claude. It is one when no board fits or something on a screen was circled, because "that" is then on the screen. For a board
    /// the pictures would not help Claude: they show what lies behind it.
    func latexAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard let wish = LaTeXWords.wish(in: sentence.text) else { return nil }
        let isOnScreen = sentence.isAboutScreen && wish.isPointedAt && !wish.isAll
        if !isOnScreen, let board = sentence.board, board.isWithoutLaTeX(for: wish) { return .says(LaTeXCopy.noMath(on: board.board).words) }
        let meant = isOnScreen ? [] : drawings.boards.meant(by: wish, pointingAt: sentence.board)
        guard meant.isEmpty else { return .says(copyLaTeX(of: meant, for: wish).words) }
        if wish.mayBeNew { return nil }
        if wish.place == .board, !isOnScreen, drawings.boards.withMath.isEmpty, let newest = drawings.boards.last {
            return .says(LaTeXCopy.noMath(on: newest.board).words)
        }
        return isDrawing ? nil : .says(LaTeXCopy.needsDrawing)
    }

    /// Copies the board that Claude started for a question that asks for LaTeX. Call it when the answer is complete. Returns what
    /// to say, or nil when the question was about something else.
    func copyAnswer(to question: String) -> String? {
        guard let wish = LaTeXWords.wish(in: question), !wish.mayBeNew else {
            if LaTeXWords.isUnclearCopy(question) { return LaTeXCopy.notUnderstood.words }
            if LaTeXWords.wantsNewWork(question) { drawings.bringsAll() }  // to be copied, whether its words have come or not
            let isReady = drawings.newMath?.board.latexKind != nil && LaTeXWords.wantsNewWork(question)
            return isReady ? LaTeXCopy.nextStep : nil
        }
        guard let new = drawings.newMath, let latex = new.board.latex(hasReasons: wish.hasReasons) else { return LaTeXCopy.nothing.words }
        // Someone who sees the formula on the screen does not look for what is missing on the board.
        guard new.missingLines == 0 else { return LaTeXCopy.incomplete(new).words }
        let done = drawings.hasSeveralNewBoards ? "The last board is on your clipboard." : "It's on your clipboard."
        return copy(latex.source, of: [new], saying: .result(of: latex, done: done)).words
    }

    /// Copies one board or several, of which each has math.
    @discardableResult
    func copyLaTeX(of boards: [OpenBoard], for wish: LaTeXWish = LaTeXWish(.board)) -> LaTeXCopy {
        let parts = boards.compactMap { board in board.board.latex(hasReasons: wish.hasReasons).map { (board: board, latex: $0) } }
        guard let first = parts.first else { return .nothing }
        guard parts.count > 1 else {
            let done = LaTeXCopy.done(first.board, isOneOfSeveral: drawings.boards.withMath.count > 1, wantsOneFormula: wish.isOneFormula)
            let result = LaTeXCopy.result(of: first.latex, done: done, lost: LaTeXCopy.lost(from: first.board))
            return copy(first.latex.source, of: [first.board], saying: result)
        }
        let sources = parts.compactMap(\.latex.display)
        let all = sources.count == parts.count ? sources.joined(separator: "\n\n") : nil
        return copy(all, of: parts.map(\.board), saying: .result(ofAll: parts))
    }

    /// Boards that were copied stay on the shelf when the conversation is forgotten, whichever way they were copied.
    private func copy(_ source: String?, of boards: [OpenBoard], saying copy: LaTeXCopy) -> LaTeXCopy {
        guard let source else { return copy }
        guard clipboard.write(source) else { return .notWritten }
        boards.forEach { shelf.hold($0.id) }
        return copy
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
    /// Whether "this" is a board that has no LaTeX form. Another one beside it must not be copied instead. People call any drawing of
    /// shapes a diagram.
    func isWithoutLaTeX(for wish: LaTeXWish) -> Bool {
        board.latexKind == nil && wish.isPointedAt && !wish.isAll && (wish.kinds.isEmpty || (wish.kinds == [.diagram] && board.ink.hasContent))
    }

    /// What Claude sent for this board and what is not on it. A map between objects that are not there is not drawn either.
    var missingLines: Int { lostLines + board.math.maps.count - board.math.drawableMaps.count }
}
