/// "Copy that board", "copy the reply", "copy the command": whole sentences that put a board on the clipboard, as the button above it does.
///
/// The words are English. Anything that says more is for Claude, and LaTeX has words of its own (`LaTeXWords`).
public enum CopyWords {
    public enum Wish: Equatable, Sendable {
        /// "Copy that", which can be about anything on the screen as well.
        case that
        /// "Copy the board", of whatever kind it is.
        case board
        /// "Copy the reply", "copy this email": a name for something that is written, which can be on the screen as well.
        case text
        /// "Copy the command": the code without the words around it.
        case code(Code)
    }

    public enum Code: Equatable, Sendable {
        case all
        /// "The command", which may be one of several.
        case one
        case last, lastLine
    }

    private static let openers = ShelfPhrase.openers.union(["just", "and", "then", "yes", "great", "perfect", "nice", "thanks", "to", "i", "want", "like", "need"])
    private static let verbs: Set<String> = ["copy", "grab"]
    private static let endings: [[String]] = [
        ["to", "my", "clipboard"], ["to", "the", "clipboard"], ["to", "clipboard"], ["for", "me"], ["thank", "you"], ["thanks"], ["please"], ["now"], ["wisp"],
    ]
    private static let pointers: Set<String> = [
        "that", "this", "it", "that one", "this one", "all of it", "all of that", "all of this", "all that", "everything", "the whole thing",
    ]
    private static let articles: Set<String> = ["the", "that", "this", "these", "those", "my", "your", "whole", "entire", "all", "both", "of", "written"]
    private static let boards: Set<String> = ["board"]
    /// A sheet is also what Numbers has.
    private static let texts: Set<String> = [
        "text", "reply", "answer", "draft", "message", "email", "mail", "letter", "list", "steps", "instructions", "translation", "summary", "recipe",
        "note", "notes", "version", "words", "essay", "post", "paper", "text board", "sheet",
    ]
    private static let codes: [String: Code] = [
        "code": .all, "commands": .all, "script": .all, "lines of code": .all, "command": .one, "snippet": .one, "line of code": .one,
        "last command": .last, "last snippet": .last, "last line of code": .lastLine,
    ]

    public static func wish(in sentence: String) -> Wish? {
        let words = Array(ShelfIndex.words(in: sentence).drop { openers.contains($0) })
        guard let verb = words.first, verbs.contains(verb) else { return nil }
        let object = withoutEnding(Array(words.dropFirst()))
        if pointers.contains(object.joined(separator: " ")) { return .that }
        let name = Array(object.drop { articles.contains($0) })
        let said = name.joined(separator: " ")
        if boards.contains(said) { return .board }
        if let code = codes[said] { return .code(code) }
        // "The last message" is one of several on the screen, and "your last answer" is what Wisp said.
        let text = name.first == "last" && object.contains("your") ? name.dropFirst().joined(separator: " ") : said
        return texts.contains(text) ? .text : nil
    }

    /// Whether a sentence that is still being said is a wish, or can become one with more words. Yes when in doubt.
    public static func mayBecomeWish(_ soFar: String) -> Bool {
        let words = ShelfIndex.words(in: soFar).drop { openers.contains($0) }
        guard let first = words.first else { return true }
        return verbs.contains(first) && words.dropFirst().allSatisfy(known.contains)
    }

    private static let known = articles.union((Array(pointers) + Array(boards) + Array(texts) + Array(codes.keys)).flatMap { $0.split(separator: " ").map(String.init) })
        .union(endings.joined())

    private static func withoutEnding(_ words: [String]) -> [String] {
        guard let ending = endings.first(where: { words.count > $0.count && words.suffix($0.count).elementsEqual($0) }) else { return words }
        return withoutEnding(words.dropLast(ending.count))
    }
}
