/// What a caption has to know about an answer: whether there is something of it to see, and whether something is about to come.
extension Drawings {
    /// A mark, the thing that the ember points at, or a board that this answer drew on and that is still open. What Wisp says by itself has no
    /// drawings, whatever is left of the answer before, and neither has another hint that is only words: `drawnID` is still from the last one.
    var isShowing: Bool {
        guard let before = answer.before else { return false }
        return hasNewMarks || isAboutToShow || answer.isPointing || boards.contains { board in
            (answer.hasDrawn && board.id == answer.drawnID) || !before.contains { $0.id == board.id }
        }
    }

    var nextLine: Captions.NextLine {
        guard answer.isRunning else { return .end }
        // A board only opens with the first thing on it.
        let hasBegunBoard = answer.newBoards > 0 && answer.closed == nil && !answer.board.hasContent
        return hasBegunBoard || answer.queue.hasDrawnLast ? .drawing : answer.splitter.nextLine
    }

    /// The ember flies to something that the answer is about.
    func showsPlace() {
        willShow()
        answer.isPointing = true
    }
}
