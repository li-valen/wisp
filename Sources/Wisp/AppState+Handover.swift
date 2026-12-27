extension AppState {
    /// A click on the slip asks like the panel does, and whatever is remembered of an answer can be handed over.
    func connectHandover() {
        drawings.handover.onAccept = { [weak self] in self?.ask($0) }
        drawings.handover.follow($lastReply)
    }

    /// The companion stays with its label for as long as the slip hangs under it: alone, "Do it for me" does not say what.
    func stayAtThePoint() async throws {
        try await pause(for: Timing.pointLinger)
        await drawings.handover.slipWent()
        try Task.checkCancellation()
    }

    /// Whoever unlocks the Mac may be somebody else, who did not see what was shown.
    func macWasLocked() {
        cancel()
        drawings.handover.forget()
    }
}
