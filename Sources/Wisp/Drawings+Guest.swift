import WispCanvas

/// Somebody at the door is answered, in front of a person who may still look at the last answer. Their boards, and the marks that stay while they
/// think, are not touched, and afterwards everything they say goes on from their own answer.
extension Drawings {
    /// What belongs to the person until the guest has gone.
    struct Aside {
        let answer: Answer
        let shownPlane: OpenBoard.ID?
        /// The boards that a guest neither clears nor changes, and that make no room for one of theirs.
        var boards: Set<OpenBoard.ID>
        /// The guest's. It offers nothing.
        let handover: Handover
    }

    func guestComes(_ handover: Handover) {
        aside = Aside(
            answer: earlier ?? answer, shownPlane: shownPlane, boards: Set(boards.map(\.id)).subtracting(guestBoards), handover: handover
        )
    }

    /// What was marked or drawn for the guest stays as long as ever.
    func guestGoes() {
        guard let aside else { return }
        let hasDrawn = answer.drawnID != nil
        guestBoards = Set(boards.map(\.id)).subtracting(aside.boards)
        (answer, earlier, self.aside) = (aside.answer, nil, nil)
        if !hasDrawn { shownPlane = aside.shownPlane.flatMap { id in boards.contains { $0.id == id } ? id : nil } }
    }

    /// Whether this one is out of reach for the answer that is arriving.
    func isAside(_ board: OpenBoard) -> Bool { aside?.boards.contains(board.id) ?? false }
}
