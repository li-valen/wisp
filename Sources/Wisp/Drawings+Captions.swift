/// What a caption has to know about an answer: whether there is something of it to see, and whether something is about to come.
extension Drawings {
    /// A mark that can be seen or comes in a moment, the thing that the ember points at, the frame around a board, or a board that this answer drew on and that is still
    /// open. What Wisp says by itself has no drawings, whatever is left of the answer before, and neither has another hint that is only words:
    /// `drawnID` is still from the last one.
    var isShowing: Bool {
        if outline != nil || hasMarksOfItsOwn || isAboutToShow || hasDueBoard { return true }
        guard let before = answer.before else { return false }
        return answer.isPointing || boards.contains { board in
            (answer.hasDrawn && board.id == answer.drawnID) || !before.contains { $0.id == board.id }
        }
    }

    /// Those that the person keeps from earlier answers are no part of this one.
    private var hasMarksOfItsOwn: Bool { allMarked.contains { answer.layers.contains($0.layer) && keeper.canSee($0) } }

    var nextLine: Captions.NextLine {
        guard answer.isRunning else { return .end }
        // A board only opens with the first thing on it.
        let hasBegunBoard = answer.newBoards > 0 && answer.closed == nil && !answer.board.hasContent
        if bringsBoardSoon { return .board }
        if answer.textSince != nil { return .drawing }
        return hasBegunBoard || answer.queue.hasDrawnLast ? .drawing : answer.splitter.nextLine
    }

    /// Something of the answer is there now, without a flight before it.
    func showsNow() {
        willShow()
        onInk?(0)
    }

    /// The ember flies to something that the answer is about.
    func showsPlace() {
        willShow()
        answer.isPointing = true
    }
}
