import WispCanvas
import WispCore

/// Puts math on the clipboard as LaTeX. Only the words of the question decide that, and never what is on a screen or in an answer.
extension AppState {
    /// Copies the newest board when that was asked, at once and without Claude. Returns what to say, or nil when this is a
    /// question for Claude. With no board open, that is the case too: "that" is then something on a screen.
    func answerAboutLaTeX(to question: String) -> String? {
        guard let wish = LaTeXWords.wish(in: question) else { return nil }
        if wish == .board, let newest = drawings.boards.last?.board { return copyLaTeX(of: newest).words }
        return isDrawing ? nil : LaTeXCopy.needsDrawing
    }

    /// Copies the board that Claude started for a question that asks for LaTeX. Call it when the answer is complete. Returns what
    /// to say, or nil when the question was about something else.
    func copyAnswer(to question: String) -> String? {
        guard LaTeXWords.wish(in: question) != nil else { return nil }
        guard let board = drawings.newBoard, board.latex != nil else { return LaTeXCopy.nothing.words }
        return copyLaTeX(of: board, done: "It's on your clipboard.").words
    }

    @discardableResult
    func copyLaTeX(of board: LiveBoard, done: String = LaTeXCopy.copied) -> LaTeXCopy {
        guard let latex = board.latex else { return .noMath(on: board) }
        guard let source = latex.source else { return .result(of: latex, done: done) }
        return clipboard.write(source) ? .result(of: latex, done: done) : .notWritten
    }

    /// Says something that Wisp knows by itself.
    func tell(_ words: String, answering question: String) async throws {
        speaker.expectAnswer(to: question)
        say(words)
        try await waitForSpeechToEnd()
        phase = .idle
    }
}
