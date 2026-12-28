import CoreGraphics
import WispCore
import WispHandsCore

/// "Hide yourself" and "come back". Only the companion goes, with its slips: marks, boards and the voice stay as they are. It is there
/// again the next time Wisp starts.
extension AppState {
    private enum Reply {
        static let hidden = "Okay. Say “come back” when you want me."
        static let back = "Here I am."
    }

    /// Returns nil for a question to Claude.
    func presenceAnswer(to sentence: Sentence) -> OwnAnswer? {
        let isAlone = drawings.boards.isEmpty && !drawings.hasAnyMarks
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

    func companionWentOrCame() {
        drawings.marksPlaces = isHidden
        if isHidden {
            speaker.captions.giveWay()  // first, or it would stand there for a moment without the ember
            drawings.answer.isPointing = false
            overlay?.hide()
        } else {
            overlay?.show()
            speaker.captions.look()
        }
    }

    // MARK: - What the companion would have done

    /// What went wrong stands on a slip beside the companion, and nowhere else while the panel is closed. What goes wrong for a guest is told to them.
    func sayIfHidden(_ message: String) {
        guard isHidden, door.guest == nil else { return }
        drawings.hears(aside: message)  // an answer may go on after it
        speaker.enqueue(message)
    }

    /// Beside the companion, and aloud when that is not there.
    func show(_ words: String) {
        notice = words
        sayIfHidden(words)
    }

    /// Why a task has stopped.
    /// - Parameter log: What was done for it. Whoever it was for may have gone by now.
    func showStop(of log: TaskLog? = nil) { show((log ?? stoppedLog ?? hands.log).wordsForStop) }

    /// Sends the companion to the lower edge of a board, where its label hides nothing. The board may be on another display, and it
    /// stays where the user is used to seeing it.
    func pointOut(_ open: OpenBoard) {
        let edge = CGPoint(x: open.frame.midX, y: open.frame.minY), label = "Here it is"
        onPoint?(edge)
        if isHidden { drawings.pointOut(open, label) } else { overlay?.visit(edge, label: label) }
    }
}
