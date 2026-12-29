import WispCanvas
import WispVisuals

/// Asking to see once more how something moves, on a plane or on a stage. Wisp does that itself, so it takes no question to Claude.
/// `MotionRequest` has the other sentences about movement.
///
/// The same words can also mean the thing Wisp just pointed at, or what it said. So they only count when a board that moves was the last
/// thing that Wisp showed. Otherwise they go to Claude, who knows what was said.
enum PlayAgain {
    private static let requests: Set<String> = [
        "play it again", "play that again", "play again", "play it once more", "play it one more time", "show it again", "show that again",
        "show me again", "show me that again", "show it to me again", "show it once more", "do it again", "do that again", "run it again", "again",
        "once more", "one more time", "replay", "replay it", "replay that", "play the motion again", "run the motion again",
    ]
    /// Said around a request, and without a meaning of their own.
    private static let fillers: Set<String> = ["please", "wisp", "can", "could", "you", "ok", "okay", "and", "now", "just"]

    /// Whether this is all that was said. Anything more is a question.
    static func isAsked(in words: String) -> Bool { requests.contains(said(in: words)) }

    /// Whether a sentence that is still being said is such a request, or can become one with more words.
    static func mayBeAsked(in soFar: String) -> Bool {
        let said = said(in: soFar)
        return requests.contains { $0.hasPrefix(said) }
    }

    private static func said(in words: String) -> String {
        words.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !fillers.contains($0) }.joined(separator: " ")
    }
}

extension AppState {
    private enum Reply {
        static let off = "Movement is turned off. You find it in my panel, under More."
        static let nothing = "Nothing moves on this board."
        static let oneSpeed = "That one is over in a moment, and has only one speed."
    }

    /// Shows once more how something moves when that is what was asked for. Returns nil for every other sentence. With something circled
    /// on a screen, "that" is there.
    func replayAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard PlayAgain.isAsked(in: sentence.text), !sentence.isAboutScreen else { return nil }
        // Beside a task: a scroll came after whatever moved, and that is to be done again.
        if isBesideTask, sentence.board == nil, drawings.shownMotion == nil, instant.command(in: sentence.text, askedIn: sentence.askedIn?.app) != nil { return nil }
        return shownMotion(sentence).map(play)
    }

    /// The one that moves and that "again" and "slower" are about: under the pointer, or else what was shown last.
    private func shownMotion(_ sentence: Sentence) -> OpenBoard? {
        let shown = drawings.boards.first { $0.id == drawings.shownMotion }
        return [sentence.board, shown, movedLast].compactMap { $0 }.first { $0.laidOut.motion?.isOffered == true }
    }

    /// Whether `motionAnswer` would take "slower".
    func isAboutMotion(_ sentence: Sentence) -> Bool { MotionRequest(sentence.text) != nil && shownMotion(sentence) != nil }

    /// What Wisp does for a task is nothing that they have asked to see, so a board that moves is meant all the same. Nil without a task: then Claude knows
    /// what came last.
    private var movedLast: OpenBoard? { isBesideTask ? drawings.movedLast : nil }

    /// "Animate it", "pause", "slower", "make a video". Nil when nothing that can move is meant, because Claude may still have something to say.
    func motionAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard let request = MotionRequest(sentence.text), !sentence.isAboutScreen else { return nil }
        switch request {
        case .stop:
            guard drawings.motion.mayFreeze else { return sentence.hasStoppedTask ? stops() : nil }
            cancel()
            instant.forget()
            drawings.motion.freeze()
            return .done
        case .stopVideo: return stopFilm()
        case .slower, .faster: return shownMotion(sentence).map { play($0, slower: request == .slower) }
        case .play: return moving(sentence).map(play)
        case .video, .silentVideo: return moving(sentence).map { film($0, isSilent: request == .silentVideo) }
        }
    }

    private func moving(_ sentence: Sentence) -> OpenBoard? { drawings.moving(sentence.board) ?? movedLast }

    /// "Pause", and nothing moves but the task, which is over with that. Claude has nothing to say about it.
    private func stops() -> OwnAnswer {
        cancel()
        hands.dropStarting()
        return .done
    }

    private func play(_ board: OpenBoard) -> OwnAnswer {
        guard drawings.motion.setting() != .never else { return .says(Reply.off) }
        cancel()
        instant.forget()
        drawings.playAgain(board.id)
        return .done
    }

    private func play(_ board: OpenBoard, slower: Bool) -> OwnAnswer {
        guard drawings.motion.setting() != .never else { return .says(Reply.off) }
        guard let player = drawings.motion.player(for: board.id) else { return .says(Reply.oneSpeed) }
        cancel()
        instant.forget()
        drawings.noteMotion(on: board.id)
        player.replay(slower: slower)
        return .done
    }

    private func film(_ board: OpenBoard, isSilent: Bool) -> OwnAnswer {
        guard board.laidOut.picture != nil else { return .says(Reply.nothing) }
        cancel()
        drawings.onFilm?(board, isSilent)
        return .done
    }

    /// Nil when none is being made.
    private func stopFilm() -> OwnAnswer? {
        let making = drawings.filming
        guard !making.isEmpty else { return nil }
        making.forEach(drawings.films.cancel)
        return .done
    }
}

extension Drawings {
    /// Wisp shows or does something else now, so "again" does not mean a movement any more. Whatever Wisp learns to do has to call this.
    func lookAway() { shownMotion = nil }

    /// The boards of which a film is being made, also those that were closed since.
    var filming: [OpenBoard.ID] { films.films.keys.filter(films.isMaking) }
    var isFilming: Bool { !filming.isEmpty }

    /// Whether a board is open on which something could move.
    var hasMotion: Bool { boards.contains(where: \.canMove) }

    /// Wisp shows this board now. When something moves on it, "again" means that.
    func look(at id: OpenBoard.ID) {
        shownMotion = boards.first { $0.id == id }?.laidOut.motion?.isOffered == true ? id : nil
    }

    /// Call it after an answer drew something on a board. Claude sends the matrix of an open plane again to show the motion again.
    func drew(_ piece: VisualPiece, on id: OpenBoard.ID, wasOpen: Bool) {
        guard boards.first(where: { $0.id == id })?.laidOut.motion?.isOffered == true else { return }
        look(at: id)
        if wasOpen, answer.told[id] == nil, case .math(.matrix) = piece { playAgain(id) }  // or it moves with its words
    }
}
