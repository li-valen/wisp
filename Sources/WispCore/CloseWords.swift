/// "Close the board", "close all boards". Whole sentences in English that name a board: "close it" can be a window or a tab, and is for Claude.
public enum CloseWords {
    public enum Wish: Equatable, Sendable { case board, all }

    private static let verbs = ["close", "clear", "put away", "take away", "get rid of"]
    private static let one = ["the board", "that board", "this board", "your board", "my board", "the last board"]
    private static let all = ["the boards", "those boards", "these boards", "your boards", "my boards", "all boards", "all the boards", "all my boards", "all your boards", "both boards"]
    /// Said around it, and without a meaning of their own.
    private static let fillers: Set<String> = ["please", "wisp", "can", "could", "you", "ok", "okay", "and", "now", "just", "um", "uh"]

    private static let wishes: [String: Wish] = {
        let sentences = { (boards: [String], wish: Wish) in verbs.flatMap { verb in boards.map { ("\(verb) \($0)", wish) } } }
        return Dictionary(uniqueKeysWithValues: sentences(one, .board) + sentences(all, .all))
    }()

    public static func wish(in sentence: String) -> Wish? { wishes[said(in: sentence)] }

    /// Whether a sentence that is still being said is such a wish, or can become one with more words.
    public static func mayBecomeWish(_ soFar: String) -> Bool {
        let said = said(in: soFar), words = soFar.spokenWords
        if wishes.keys.contains(where: { $0.hasPrefix(said) }) { return true }
        // Half of "please".
        return words.count == 1 && fillers.contains { $0.hasPrefix(words[0]) }
    }

    private static func said(in sentence: String) -> String { sentence.spokenWords.filter { !fillers.contains($0) }.joined(separator: " ") }
}
