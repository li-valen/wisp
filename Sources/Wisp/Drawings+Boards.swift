import CoreGraphics
import WispCanvas
import WispVisuals

/// What the user does with boards, on the screen and on the shelf.
extension Drawings {
    func move(_ id: OpenBoard.ID, to origin: CGPoint) {
        guard let height = boards.first(where: { $0.id == id })?.frame.height else { return }
        change(id) { board in
            // Its top left corner is where the user put it, whichever size it has.
            let corner = CGPoint(x: origin.x, y: origin.y + (height - board.frame.height))
            return board.at(CGRect(origin: corner, size: board.frame.size), byHand: true)
        }
    }

    func togglePin(_ id: OpenBoard.ID) {
        guard let board = boards.first(where: { $0.id == id }) else { return }
        let pinned = board.pinned(!board.isPinned)
        change(id) { $0.pinned(pinned.isPinned) }
        if answer.changed.contains(where: { $0.id == id }) { keep(pinned) } else { onKeep?([pinned]) }
    }

    func close(_ id: OpenBoard.ID) {
        if id == answer.boardID {
            answer.closed = id == answer.drawnID ? .own : .subject
            if answer.closed == .own { (answer.closedID, answer.lostLines) = (id, lostLines) } else { answer.board = LiveVisual() }
            (answer.boardID, answer.hasUnsettledBoard) = (nil, false)
        }
        boards = boards.filter { $0.id != id }
        answer.coming = answer.coming.filter { $0.id != id }
        answer.before = answer.before?.filter { $0.id != id }
    }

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
        aside?.boards.insert(id)
        return true
    }

    /// Closes a board that was deleted from the shelf. The rest of an answer must not put it back there. Whoever asks for more of it
    /// gets a new one.
    func discard(_ id: OpenBoard.ID) {
        close(id)
        if answer.closedID == id { answer.closedID = nil }
        answer.changed = answer.changed.filter { $0.id != id }
    }

    /// What the user does to a board also holds for the board that comes back when the answer is taken back.
    private func change(_ id: OpenBoard.ID, _ change: (OpenBoard) -> OpenBoard) {
        boards = boards.map { $0.id == id ? change($0) : $0 }
        answer.before = answer.before?.map { $0.id == id ? change($0) : $0 }
    }

    // MARK: - What the shelf hears

    /// Tells the shelf about boards that changed. What an answer draws waits for its end, because a refused one takes it back.
    func keep(_ board: OpenBoard? = nil) {
        if let board { answer.changed = answer.changed.filter { $0.id != board.id } + [board] }
        guard !answer.isRunning, !answer.changed.isEmpty else { return }
        noteRewritten()
        onKeep?(answer.changed)
        answer.changed = []
    }

    func replace(_ board: OpenBoard) {
        boards = boards.map { $0.id == board.id ? board : $0 }
    }
}
