import WispCanvas
import WispVisuals

/// Asking to see the motion of a plane once more. Wisp does that itself, so it takes no question to Claude.
///
/// The same words can also mean the thing Wisp just pointed at, or what it said. So they only count when a plane was the last thing
/// that Wisp showed. Otherwise they go to Claude, who knows what was said and can send the matrix again.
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
    /// Moves a plane once more when that is what was asked for: the one that was circled or is under the pointer, or else the one that was
    /// shown last. Returns nil for every other sentence. With something circled on a screen, "that" is there.
    func replayAnswer(to sentence: Sentence) -> OwnAnswer? {
        guard PlayAgain.isAsked(in: sentence.text), !sentence.isAboutScreen else { return nil }
        let shown = drawings.boards.first { $0.id == drawings.shownPlane }
        guard let board = [sentence.board, shown].compactMap({ $0 }).first(where: { $0.laidOut.replayed != nil }) else { return nil }
        cancel()
        drawings.playAgain(board.id)
        return .done
    }
}

extension Drawings {
    /// Wisp shows or does something else now, so "again" does not mean a plane any more. Whatever Wisp learns to do has to call this.
    func lookAway() { shownPlane = nil }

    /// Whether a plane is open that could move again.
    var hasPlane: Bool { boards.contains { $0.laidOut.replayed != nil } }

    /// Wisp shows this board now. When it is a plane, "again" means that one.
    func look(at id: OpenBoard.ID) {
        shownPlane = boards.first { $0.id == id }?.laidOut.replayed == nil ? nil : id
    }

    /// Moves the plane on a board once more, which is then the one that "again" means. Nothing else on the paper changes.
    func playAgain(_ id: OpenBoard.ID) {
        guard let board = boards.first(where: { $0.id == id }), let plane = board.laidOut.replayed else { return }
        shownPlane = id
        replace(board.showing(board.board, plane, paper: board.paper, in: board.frame))
    }

    /// Call it after an answer drew something on a board. Claude sends the matrix of an open plane again to show the motion again.
    func drew(_ piece: VisualPiece, on id: OpenBoard.ID, wasOpen: Bool) {
        guard boards.first(where: { $0.id == id })?.laidOut.motion?.isOffered == true else { return }
        look(at: id)
        if wasOpen, case .math(.matrix) = piece { playAgain(id) }
    }
}
