import WispVisuals

/// Boards that come back from the shelf, and those that were deleted there.
extension Drawings {
    /// Puts a board from the shelf back on the screen, in a free place. From then on it is like any other. An answer that is
    /// being drawn goes on with its own board. Returns false when that changes nothing, because the board is open already.
    @discardableResult
    func open(_ board: LiveVisual, id: OpenBoard.ID, isPinned: Bool, lostLines: Int = 0, continues: OpenBoard.ID? = nil) -> Bool {
        guard !boards.contains(where: { $0.id == id }) else { return false }
        let running = answer
        answer = Answer(pointer: pointer(), boardID: id, linked: Linked(continues: continues), isRunning: true, lostLines: lostLines)
        show(board, isDone: true, isPinned: isPinned, isBack: true)
        answer = running
        guard let opened = boards.first(where: { $0.id == id }) else { return false }
        answer.before? += [opened]
        return true
    }

    /// Closes a board that was deleted from the shelf. The rest of an answer must not put it back there. Whoever asks for more of it
    /// gets a new one.
    func discard(_ id: OpenBoard.ID) {
        close(id)
        if answer.closedID == id { answer.closedID = nil }
        answer.changed = answer.changed.filter { $0.id != id }
    }
}
