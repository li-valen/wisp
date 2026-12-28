/// The words of a question, without everything that changes nothing about a request for LaTeX: what the copy is for, whether the
/// reasons go along, and set phrases.
struct LaTeXSentence {
    static let latex = "latex"
    /// Where the user's own work is. It can be what a copy is for, or the place of a formula.
    static let papers: Set<String> = [
        "overleaf", "document", "doc", "homework", "pset", "assignment", "notes", "report", "essay", "thesis", "paper", "writeup",
    ]

    let words: [String]
    let hasReasons: Bool

    /// Whoever asks for a copy says less than this, purpose and all. What follows goes through all words for each word, and a chapter that somebody has pasted
    /// would hold up everything for seconds.
    static let longest = 60

    init(_ text: String) {
        let all = Self.split(text)
        (words, hasReasons) = all.count > Self.longest ? (all, true) : Self.withoutReasons(Self.withoutPurpose(Self.normalized(all)))
    }

    // MARK: Words

    /// What a speech recognizer writes for "LaTeX", as one word or two.
    private static let heard: Set<String> = [latex, "latek", "latech", "lateck", "laytech", "laytek", "laytex"]
    private static let starts: Set<String> = ["la", "lay", "law", "lah"], ends: Set<String> = ["tech", "tek", "tex", "teck"]
    /// Two words that say something else, or nothing, when they stand together.
    private static let phrases: [[String]: [String]] = [
        ["for", "me"]: [], ["right", "now"]: [], ["right", "away"]: [], ["thank", "you"]: [], ["what", "is"]: ["what"],
        ["problem", "set"]: ["pset"], ["long", "exact"]: ["exact"], ["short", "exact"]: ["exact"],
    ]
    private static let praise: Set<String> = ["correct", "right", "exact", "proper", "clean", "plain", "full", "complete", "raw", "actual"]

    static func split(_ text: String) -> [String] {
        let plainText = text.lowercased().filter { $0 != "'" && $0 != "’" }
        return plainText.split { !$0.isLetter && !$0.isNumber }.map(String.init).reduce(into: []) { words, word in
            if heard.contains(word) { return words.append(latex) }
            guard ends.contains(word), let last = words.last, starts.contains(last) else { return words.append(word) }
            words[words.count - 1] = latex
        }
    }

    /// Words that a request can lose on its way here, and what is said between them. After "LaTeX" it may also say what the copy is for.
    static let lost = praise.union(reasons).union(starts).union(ends).union(phrases.keys.joined()).union([
        "with", "without", "whats", "has", "us", "is",
    ])
    static let purposes = purposeWords.union(copying)

    private static func normalized(_ words: [String]) -> [String] {
        let joined = words.map { $0 == "whats" ? "what" : $0 }.reduce(into: [String]()) { written, word in
            if let last = written.last, let short = phrases[[last, word]] { return written = written.dropLast() + short }
            written.append(word)
        }
        return zip(joined.indices, joined).compactMap { index, word in
            guard index > 0, index + 1 < joined.count, joined[index + 1] == latex else { return word }
            // "The correct LaTeX" is any LaTeX, while "correct this LaTeX" is another request.
            if praise.contains(word) { return nil }
            // Said quickly, "copy that as LaTeX" is heard like this.
            return ["is", "has", "us"].contains(word) && joined.contains("copy") ? "as" : word
        }
    }

    // MARK: Reasons

    private static let reasons: Set<String> = [
        "reason", "reasons", "note", "notes", "explanation", "explanations", "comment", "comments", "annotations", "words", "text",
    ]

    /// "Without the reasons" and "with the reasons".
    private static func withoutReasons(_ words: [String]) -> (words: [String], hasReasons: Bool) {
        guard let start = words.firstIndex(where: { $0 == "with" || $0 == "without" }),
              let end = words[start...].prefix(3).firstIndex(where: reasons.contains) else { return (words, true) }
        return (Array(words[..<start] + words[(end + 1)...]), words[start] == "with")
    }

    // MARK: Purpose

    private static let uses: Set<String> = ["paste", "use", "insert", "include", "submit", "print", "send", "share", "hand", "put", "add", "edit"]
    /// The rest of what a purpose may say. With any other word it could be a second request, and then all of it is for Claude.
    private static let purposeWords = uses.union(papers).union([
        "so", "that", "this", "it", "them", "i", "we", "can", "could", "to", "in", "into", "on", "onto", "for", "my", "our", "the", "a", "new",
        "later", "directly", "straight", "class", "professor", "friend", "friends", "group", "compile", "and", "file",
    ])
    private static let owners: Set<String> = ["my", "our", "the", "a", "new"]
    private static let copying: Set<String> = ["then", "copy", "put", "it", "that", "to", "on", "onto", "my", "the", "clipboard"]
    /// Words that come with the thing that a sentence is about.
    private static let subjects: Set<String> = ["this", "that", "these", "those", "it", "as", "in", "into", "for", "of"]
    /// Someone who says "put it into Overleaf" wants it put there, and not copied.
    static let movers: Set<String> = ["put", "write", "send", "do", "make"]

    /// Cuts "so I can paste it into Overleaf", "for my homework" and "and copy it" off the end.
    private static func withoutPurpose(_ words: [String]) -> [String] {
        let start = words.indices.dropFirst().first { index in
            isPurpose(words[index...], after: words[..<index])
        }
        return start.map { Array(words[..<$0]) } ?? words
    }

    private static func isPurpose(_ rest: ArraySlice<String>, after request: ArraySlice<String>) -> Bool {
        guard request.contains(latex), let first = rest.first, rest.count > 1 else { return false }
        let others = Set(rest.dropFirst())
        let isPlace = others.isSubset(of: papers.union(owners)) && !papers.isDisjoint(with: others)
        switch first {
        // Whatever is asked of Wisp ends up on the clipboard.
        case "and", "then": return others.isSubset(of: copying) && (others.contains("copy") || others.contains("clipboard"))
        case "so": return ["i", "we", "that", "it"].contains(rest.dropFirst().first) && others.isSubset(of: purposeWords)
        case "to" where rest.dropFirst().first.map(uses.contains) ?? false: return others.isSubset(of: purposeWords)
        case "to", "into", "onto": return isPlace && movers.isDisjoint(with: request)
        // "The LaTeX for my homework" is about the homework, unless something else was named before.
        case "for": return isPlace && (!subjects.isDisjoint(with: request) || (request.contains("copy") && others.contains("my")))
        default: return false
        }
    }
}
