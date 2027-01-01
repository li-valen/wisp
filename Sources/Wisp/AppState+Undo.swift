import Foundation
import WispCore
import WispHandsCore

/// Where the last thing was done that Wisp did by itself.
enum OwnDeed {
    /// In the app in front, where Command+Z takes it back.
    case inFront
    /// It copied, opened or switched something of its own.
    case elsewhere
}

/// "Undo that" is about what was done last. That is the key only if it was done in the app in front. Command+Z would take back the person's own last
/// words there, and Wisp would not even know.
extension AppState {
    static let wordsForPutBack = "It's back as it was."

    /// Puts a board back as it was before the last answer changed it. Returns nil for everything else that "that" can be.
    func undoAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard InstantWords.undoesThat(sentence.text), !sentence.isAboutScreen, ownDeed == nil, sentence.board.map(drawings.hasRewritten) ?? true,
              let gone = drawings.putBack() else { return nil }
        shelf.remove(gone)
        return .says(Self.wordsForPutBack)
    }

    /// What "undo that" is about after a short command. A scroll or another tab leaves that to what was done before. What was done for a guest is nothing that
    /// the person has done, but they have seen it, and their next question says so.
    /// - Parameter place: Where it is done. They may be somewhere else by now.
    func noteDeed(_ wish: InstantWish, in place: FrontPlace? = nil) {
        guard let deed = deed(of: wish) else { return }
        if door.guest != nil {
            door.current?.hasWorked = true
        } else {
            (ownDeed, deedPlace) = (deed, place)
            door.somethingElseWasDone()
        }
    }

    private func deed(of wish: InstantWish) -> OwnDeed? {
        switch wish {
        // The key would take back what the person has written in the app that has come up, or while they turned the sound.
        case .open, .volume, .answer(.copy), .shot: .elsewhere
        case .key, .click, .type, .answer(.insert), .answer(.paste): wish.isUndoneByKey ? .inFront : nil
        case .scroll, .browserKey, .again, .stop: nil
        }
    }

    /// It was tried and did not work, so the key would take back something else.
    func noteFailure(_ news: InstantHands.News?, of wish: InstantWish) {
        guard case .says = news else { return }
        if door.guest != nil { door.current?.hasWorked = false } else if wish.isUndoneByKey { ownDeed = .elsewhere }
    }

    /// Whether "undo that" is about something that Command+Z would not undo. Then Claude has to find out what.
    func isUndoElsewhere(_ sentence: Sentence) -> Bool {
        guard InstantWords.undoesThat(sentence.text) else { return false }
        // What was done for somebody else since then would go first, and that may be what they mean.
        if sentence.isAboutScreen || sentence.board != nil || door.wasLast { return true }
        // They are where they have said it, or were until a moment ago.
        let here = sentence.askedIn ?? frontPlace
        if let ownDeed { return ownDeed == .elsewhere || deedPlace.map { done in here.map { !done.isSameWindow(as: $0) } ?? true } ?? false }
        return drawings.hasDrawnLast || hands.log.hasWorkedElsewhere(than: here?.app)
    }
}

extension TaskLog {
    /// Whether the last step of the task was done in another window than the one that they have in front now, or was nothing that a key takes back.
    func hasWorkedElsewhere(than front: pid_t?) -> Bool {
        guard trace.hasDone, let step = lastStep else { return false }
        guard step.command.isUndoneByKey else { return true }
        guard let app = step.app else { return false }
        guard app.sight == .inFront else { return true }
        return app.pid.map { front != nil && $0 != front } ?? false
    }
}

private extension HandCommand {
    var isUndoneByKey: Bool {
        switch self {
        case .click, .type, .key, .drag, .menu: true
        case .open, .focus, .scroll, .wait, .done: false
        }
    }
}
