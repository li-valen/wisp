/// A sentence that is for the shelf and not for Claude: "show my boards", or "bring back the rank nullity board".
///
/// It has to be the whole sentence. Anything that says more is a question. The words are English.
public enum ShelfPhrase: Equatable, Sendable {
    case showAll
    /// The words that name a board, in small letters.
    case bringBack(String)
    /// The same, from a sentence that does not say that it is a board, such as "bring back rank nullity" or "reopen the tab".
    case bringBackAnything(String)
    /// The same, from a sentence that can just as well be about something on the screen, such as "open the project timeline".
    case open(String)
    /// The one that was closed last. The kind is what the sentence calls it, if that leaves no doubt, as `ShelfEntry` has it.
    case bringBackLast(kind: String?)
    /// "Reopen it": the board that was closed last, if one was closed at all.
    case bringBackClosed

    static let openers: Set<String> = ["hey", "ok", "okay", "wisp", "please", "can", "could", "would", "will", "you", "now"]
    static let closers: Set<String> = ["please", "thanks", "wisp", "now"]
    private static let owners: Set<String> = ["the", "my", "our"]
    static let articles = owners.union(["that", "this", "a", "an"])
    /// "Open a board" and "open a new chart" ask for one that is not there yet.
    private static let unmade: Set<String> = ["a", "an", "new", "blank", "empty", "another"]
    static let nouns: Set<String> = ["board", "diagram", "chart", "flowchart", "drawing", "graph", "timeline", "tree", "sheet", "plot", "sketch"]
    /// Diagram, drawing, graph and sheet are said about any board.
    static let kinds = [
        "chart": "chart", "flowchart": "flow", "flow": "flow", "timeline": "timeline", "tree": "tree", "cycle": "cycle", "comparison": "compare",
        "math": "math", "plane": "plane", "plot": "plot", "grid": "grid", "sketch": "sketch",
    ]
    private static let last: Set<String> = ["last", "latest", "previous", "last one"]
    private static let pointers: Set<String> = ["it", "that", "this", "that one", "this one"]
    static let allBoards: Set<String> = [
        "show boards", "show all boards", "open boards", "open all boards", "where are boards", "see boards", "show board shelf", "open board shelf",
        "show shelf", "open shelf", "show shelf of boards",
    ]
    /// What is heard when the last letter of "show my boards" gets lost. "The board" can be anything on the screen.
    static let myBoards: Set<String> = ["show my board", "open my board", "see my board", "where is my board"]

    public init?(_ sentence: String) {
        let words = Self.trimmed(ShelfIndex.words(in: sentence))
        if Self.isForAll(words) {
            self = .showAll
        } else if let words = Self.wordsAfterBringBack(in: words) {
            guard let request = Self.request(toBringBack: words) else { return nil }
            self = request
        } else {
            let isAgain = words.last == "again"
            guard let rest = Self.wordsAfterOpen(in: isAgain ? words.dropLast() : words, isAgain: isAgain),
                  let (name, noun) = Self.subject(of: rest, mustSayBoard: true), !name.isEmpty else { return nil }
            // "Open the last sheet" is about a sheet on the screen.
            guard !Self.last.contains(name) || noun == "board" || isAgain else { return nil }
            self = Self.last.contains(name) ? .bringBackLast(kind: Self.kinds[noun ?? ""]) : .open(name)
        }
    }

    private static func request(toBringBack words: [String]) -> ShelfPhrase? {
        if pointers.contains(words.joined(separator: " ")) { return .bringBackClosed }
        guard let (name, noun) = subject(of: words, mustSayBoard: false) else { return nil }
        let isLast = name.isEmpty || last.contains(name)
        let kind = kinds[isLast ? noun ?? "" : name]
        if isLast || kind != nil { return .bringBackLast(kind: kind) }
        return noun == nil ? .bringBackAnything(name) : .bringBack(name)
    }

    static func trimmed(_ words: [String]) -> [String] {
        let rest = words.drop { openers.contains($0) }
        return Array(rest.reversed().drop { closers.contains($0) }.reversed())
    }

    private static func isForAll(_ words: [String]) -> Bool {
        let words = words.filter { $0 != "me" }
        let names = words.filter { !articles.contains($0) }
        return allBoards.contains(names.joined(separator: " ")) || myBoards.contains(words.joined(separator: " "))
    }

    private static func wordsAfterBringBack(in words: [String]) -> [String]? {
        for start in [["bring", "back"], ["get", "back"], ["reopen"], ["re", "open"]] where words.starts(with: start) {
            return Array(words.dropFirst(start.count))
        }
        guard let first = words.first, ["bring", "get"].contains(first), words.last == "back" else { return nil }
        let rest = Array(words.dropFirst().dropLast())
        return rest.last.map(nouns.contains) ?? false ? rest : nil
    }

    /// "Open" and "show" are said about other things as well. "Show me the login flow" is a question, so without "again" it has
    /// to be "the login flow board".
    private static func wordsAfterOpen(in words: [String], isAgain: Bool) -> [String]? {
        guard let first = words.first, first == "open" || first == "show" else { return nil }
        let rest = Array(words.dropFirst().drop { $0 == "me" })
        guard let subject = rest.first(where: { !owners.contains($0) }), !unmade.contains(subject) else { return nil }
        let isCertain = articles.contains(rest[0]) && rest.contains("board")
        return first == "open" || isAgain || isCertain ? rest : nil
    }

    /// The name without the words around it: "the X board", "my board about X", or only "X". And the word for a board.
    private static func subject(of words: [String], mustSayBoard: Bool) -> (name: String, noun: String?)? {
        let words = Array(words.drop { articles.contains($0) })
        guard let first = words.first, let end = words.last else { return nil }
        if nouns.contains(first), words.count > 2, ["about", "of", "on", "with", "for"].contains(words[1]) {
            return (words.dropFirst(2).drop { articles.contains($0) }.joined(separator: " "), first)
        }
        if nouns.contains(end) { return (words.dropLast().joined(separator: " "), end) }
        // "Bring back the X board and add a line" asks for more than the shelf can do.
        return mustSayBoard || words.contains("board") ? nil : (words.joined(separator: " "), nil)
    }
}
