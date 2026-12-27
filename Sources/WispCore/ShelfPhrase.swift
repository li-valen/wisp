/// A sentence that is for the shelf and not for Claude: "show my boards", or "bring back the rank nullity board".
///
/// It has to be the whole sentence. Anything that says more is a question. The words are English.
public enum ShelfPhrase: Equatable, Sendable {
    case showAll
    /// The words that name a board, in small letters.
    case bringBack(String)
    /// The one that was closed last.
    case bringBackLast

    private static let openers: Set<String> = ["hey", "ok", "okay", "wisp", "please", "can", "could", "would", "will", "you", "now"]
    private static let closers: Set<String> = ["please", "thanks", "wisp", "now"]
    private static let articles: Set<String> = ["the", "my", "that", "this", "a", "an", "our"]
    private static let nouns: Set<String> = ["board", "diagram", "chart", "drawing", "graph", "timeline", "tree", "sheet"]
    private static let last: Set<String> = ["", "last", "latest", "previous", "last one"]
    private static let allBoards: Set<String> = [
        "show boards", "show all boards", "open boards", "open all boards", "where are boards", "see boards", "show board shelf", "open board shelf",
        "show shelf", "open shelf", "show shelf of boards",
    ]

    public init?(_ sentence: String) {
        let words = Self.trimmed(ShelfIndex.words(in: sentence))
        if Self.allBoards.contains(words.filter { !Self.articles.contains($0) && $0 != "me" }.joined(separator: " ")) {
            self = .showAll
            return
        }
        guard let request = Self.request(in: words), let name = Self.name(in: request.words, mustSayBoard: request.isVague),
              !(request.isVague && name.isEmpty) else { return nil }
        self = Self.last.contains(name) ? .bringBackLast : .bringBack(name)
    }

    private static func trimmed(_ words: [String]) -> [String] {
        let rest = words.drop { openers.contains($0) }
        return Array(rest.reversed().drop { closers.contains($0) }.reversed())
    }

    /// What comes after "bring back", or between "open" and "again". "Open" and "show" are said about other things as well, so
    /// those are vague: they need the word board, and a name.
    private static func request(in words: [String]) -> (words: [String], isVague: Bool)? {
        for start in [["bring", "back"], ["get", "back"], ["reopen"], ["re", "open"]] where words.starts(with: start) {
            return (Array(words.dropFirst(start.count)), false)
        }
        guard let first = words.first, let end = words.last else { return nil }
        if first == "bring" || first == "get", end == "back" {
            let rest = Array(words.dropFirst().dropLast())
            return rest.last.map(nouns.contains) ?? false ? (rest, false) : nil
        }
        guard first == "open" || (first == "show" && end == "again") else { return nil }
        let rest = words.dropFirst().drop { $0 == "me" }
        return (Array(end == "again" ? rest.dropLast() : rest), true)
    }

    /// The name without the words around it: "the X board", "my board about X", or only "X".
    private static func name(in words: [String], mustSayBoard: Bool) -> String? {
        let words = Array(words.drop { articles.contains($0) })
        guard let first = words.first, let end = words.last else { return nil }
        if nouns.contains(first), words.count > 2, ["about", "of", "on", "with", "for"].contains(words[1]) {
            return words.dropFirst(2).drop { articles.contains($0) }.joined(separator: " ")
        }
        if nouns.contains(end) { return words.dropLast().joined(separator: " ") }
        // "Bring back the X board and add a line" asks for more than the shelf can do.
        return mustSayBoard || words.contains("board") ? nil : words.joined(separator: " ")
    }
}
