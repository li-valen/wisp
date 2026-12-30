import WispCore

/// "Do it for me", right after Wisp showed how. Claude always does it, with new pictures: Wisp only says what was shown.
extension AppState {
    /// A click on the slip asks like the panel does.
    func connectHandover() {
        let handover = drawings.handover
        handover.canAct = { [weak self] in self.map { $0.permissions.accessibility && $0.hands.canWork } ?? false }
        handover.onAccept = { [weak self] in self?.ask($0) }
        handover.control = { [weak self] in self?.hands.control(at: $0) }
    }

    /// Whether the words hand over what was shown before. Changes nothing. With something circled, "do this for me" means that, and a
    /// check of a proof says itself how to go on.
    func isHandover(_ question: String, marked: Traced, check: String?) -> Bool {
        check == nil && marked.items.isEmpty && drawings.handover.takes(question) != nil
    }

    /// The companion stays with its label for as long as the slip hangs under it: alone, "Do it for me" does not say what. Nothing waits
    /// here for that, because whoever waited would hold on to the pictures of the answer.
    func leaveThePoint() {
        guard drawings.handover.slip != nil else { return goHome() }
        drawings.handover.onGone = { [weak self] in self?.goHome() }
    }

    private func goHome() { overlay?.returnHome() }

    /// Whoever unlocks the Mac may be somebody else, who did not see what was shown.
    func macWasLocked() {
        taskEnd = .lock
        cancel()
        guide.end()
        drawings.handover.forget()
        drawings.keeper.forget()
        hands.log.forget()
        taskSlip.forget()
        diary.forgetNote()
    }
}
