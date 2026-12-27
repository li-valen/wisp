import WispCanvas

/// Asking to see the motion of a plane once more. Wisp does that itself, so it takes no question to Claude.
enum PlayAgain {
    private static let requests: Set<String> = [
        "play it again", "play that again", "play again", "play it once more", "play it one more time", "show it again", "show that again",
        "show me again", "show me that again", "show it to me again", "show it once more", "do it again", "do that again", "run it again", "again",
        "once more", "one more time", "replay", "replay it", "replay that",
    ]
    /// Said around a request, and without a meaning of their own.
    private static let fillers: Set<String> = ["please", "wisp", "can", "could", "you", "ok", "okay", "and", "now", "just"]

    /// Whether this is all that was said. Anything more is a question.
    static func isAsked(in words: String) -> Bool {
        let said = words.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return requests.contains(said.filter { !fillers.contains($0) }.joined(separator: " "))
    }
}

extension AppState {
    /// Moves the plane that is open once more when that is what was asked for. Returns false for every other question, and while
    /// no plane is open.
    func playAgain(_ words: String) -> Bool {
        guard PlayAgain.isAsked(in: words), let board = drawings.boards.last(where: { $0.laidOut.replayed != nil }) else { return false }
        cancel()
        drawings.playAgain(board.id)
        return true
    }
}
