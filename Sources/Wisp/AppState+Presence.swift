import WispCore
import WispHandsCore

/// "Hide yourself" and "come back". Only the companion goes, with its slips: marks, boards and the voice stay as they are. It is there
/// again the next time Wisp starts.
extension AppState {
    private enum Reply {
        static let hidden = "Okay. Say come back when you want me."
        static let back = "Here I am."
    }

    /// Returns nil for a question to Claude.
    func presenceAnswer(to sentence: Sentence) -> OwnAnswer? {
        // Asking takes the marks away, so a mark that was in the way may be gone by now.
        let isAlone = drawings.boards.isEmpty && !drawings.hadMarks
        switch PresenceWords.wish(in: sentence.text, isAlone: isAlone) {
        case .hide:
            isHidden = true
            return .says(Reply.hidden)
        case .comeBack where isHidden:
            isHidden = false
            return .says(Reply.back)
        case .comeBack, nil: return nil
        }
    }

    /// The button in the panel, and the switch under More. What Wisp said when it went or came back is not true any more then.
    func showCompanion(_ isShown: Bool = true) {
        isHidden = !isShown
        if notice == Reply.hidden || notice == Reply.back { notice = nil }
    }

    /// What went wrong stands on a slip beside the companion, and nowhere else while the panel is closed.
    func sayIfHidden(_ message: String) {
        if isHidden { speaker.enqueue(message) }
    }

    /// Why a task has stopped.
    func showStop(by reason: StopReason) {
        let words = hands.log.words(forStopBy: reason)
        notice = words
        sayIfHidden(words)
    }

}
