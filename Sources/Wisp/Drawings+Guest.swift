import WispCanvas

/// Somebody at the door is answered, in front of a person who may still look at the last answer. Their boards, and the marks that stay while they
/// think, are not touched, and afterwards everything they say goes on from their own answer.
extension Drawings {
    /// What belongs to the person until the guest has gone.
    struct Aside {
        let answer: Answer
        /// What "that" is for them.
        let that: WhatIsMeant
        let shownMotion: OpenBoard.ID?
        /// The boards that a guest neither clears nor changes, and that make no room for one of theirs.
        var boards: Set<OpenBoard.ID>
        /// Whether the marks are still the person's, on the screens as they were then, although the guest is answered with new pictures.
        var keepsMarks = false
        /// The guest's. It offers nothing.
        let handover: Handover
    }

    func guestComes(_ handover: Handover) {
        aside = Aside(
            answer: lastAnswer, that: that, shownMotion: shownMotion, boards: Set(boards.map(\.id)).subtracting(guestBoards), handover: handover
        )
        keeper.guestComes()
    }

    /// What was marked or drawn for the guest stays as long as ever.
    func guestGoes() {
        guard let aside else { return }
        forgetTheRest()  // they may ask for something else while the companion still draws
        let hasDrawn = answer.drawnID != nil, hasTheirMarks = hasLastingMarks && !areMarksOfGuest
        guestBoards = Set(boards.map(\.id)).subtracting(aside.boards)
        drawnForGuests.formUnion(guestBoards)
        let cutOff = that.cutOff  // the guest's boards can be copied as well
        (answer, earlier, that, self.aside) = (aside.answer, nil, aside.that, nil)
        that.cutOff.formUnion(cutOff)
        keeper.guestGoes()
        // They went with the first step, or the guest's took their place.
        if !hasTheirMarks { answer.marksStay = false }
        if !hasDrawn { shownMotion = aside.shownMotion.flatMap { id in boards.contains { $0.id == id } ? id : nil } }
    }

    /// Whether this one is out of reach for the answer that is arriving.
    func isAside(_ board: OpenBoard) -> Bool { aside?.boards.contains(board.id) ?? false }
    /// Whether it was drawn for somebody else since the person's last answer.
    func isOfGuest(_ board: OpenBoard) -> Bool { guestBoards.contains(board.id) || aside != nil && !isAside(board) }

    /// Whether marks stay on the screens for the person while somebody else is answered.
    var areTheirMarksUp: Bool { aside != nil && hasLastingMarks && !areMarksOfGuest }

    /// Call it when an answer begins.
    /// - Returns: Whether the marks on the screens stay, because the answer is not for the person that they are for.
    func keepsMarksAside() -> Bool {
        let keepsMarks = areTheirMarksUp
        aside?.keepsMarks = keepsMarks
        if !keepsMarks { areMarksOfGuest = aside != nil }
        return keepsMarks
    }

    /// Call it before anything is marked or pointed at. The first thing that a guest wants to have shown takes the place of the marks that stay,
    /// and is measured in the pictures of its own answer.
    func takeScreens() {
        guard aside?.keepsMarks == true else { return }
        removeMarks()
        aside?.keepsMarks = false
        (areMarksOfGuest, answer.marksStay, marksTakeEscape) = (true, false, false)
        screens = Self.screens(for: answer.pictures)
        readPictures()
    }

    static func screens(for pictures: [CapturedScreen]) -> [DrawnScreen] {
        pictures.enumerated().map { DrawnScreen(id: $0 + 1, displayFrame: $1.displayFrame, picture: $1.image.size) }
    }

    /// The person has asked for what is marked, pointed at or offered there, a moment ago. "Keep that there" would still be about it. Marks that stay for
    /// minutes count as long as Escape is taken for them.
    var isLookedAt: Bool {
        let isShown = screens.hasMarks || keeper.pointed != nil
        return ownHandover.slip != nil || isShown && !areMarksOfGuest && (!answer.marksStay || marksTakeEscape)
    }
}
