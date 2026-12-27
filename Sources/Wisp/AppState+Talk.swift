import WispCore

/// Talking without holding the keys: a click on the microphone in the panel begins it, and the next click, Return or the talk shortcut
/// asks. Escape, a lock and closing the panel drop it. Everything else is as in a hold, the head start as well.
extension AppState {
    /// Whether a click has opened the microphone.
    var isTalking: Bool { press?.way == .click }

    /// - Parameter isMouse: Not for VoiceOver, which presses without the mouse.
    func clickMicrophone(withMouse isMouse: Bool = true) {
        if isTalking {
            if isMouse { early.noteOwnClick() }
            endTalk()
        } else {
            typed.callCursor()  // so that Return and Escape come here
            beginListening(by: .click)
        }
    }

    /// Asks what was said since the click. False if nobody talks that way.
    @discardableResult
    func endTalk() -> Bool {
        guard isTalking, let press else { return false }
        // Sooner than this it is the second half of a double click.
        if press.startedAt.duration(to: .now) >= Timing.shortestQuestion { finishListening() }
        return true
    }

    /// Throws away what was said since the click. False if nobody talks that way.
    @discardableResult
    func dropTalk() -> Bool {
        guard isTalking else { return false }
        abandonListening()
        return true
    }

    // MARK: - Holds that were no question

    func finishTap(_ tap: Press) {
        abandonListening()
        noteTap(from: tap.startedAt, to: .now)
    }

    /// The keys were not held for a question after all. What was heard is thrown away, a paused answer goes on, and a message is there again.
    func abandonListening() {
        guard let press else { return }
        endPress()
        dropHeadStart()
        dictation.cancel()
        speaker.resume()
        if phase == .listening { phase = press.before }
        if press.hasStoppedTask { notice = hands.log.words(forStopBy: .talkShortcut) }
    }
}
