/// Whether the words after "type" are the text itself, or say what kind of text it should be, where it goes, and what comes next.
///
/// Too strict costs a few seconds, because Claude types it then. Too generous leaves "a reply to Anna" in somebody's mail.
struct TextOrTask {
    /// In small letters, with their apostrophes.
    private let words: [String]

    init(_ text: String) {
        words = text.lowercased().replacingOccurrences(of: "’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
    }

    func isText(among names: OpenNames) -> Bool { isPlain(names) && (isSaying || !isNameOfText) }

    /// "Type that" can go on with "works for me", "type on" with "my way", and "type nice message" with "by the way".
    func mayBecomeText(among names: OpenNames) -> Bool {
        isPlain(names) || words.count == 1 && Self.pointers.contains(words[0]) || Self.sayings.contains { $0.count > words.count && $0.starts(with: words) }
    }

    /// Whether nothing in it speaks against it, but for a last word that more words could still change.
    private func isPlain(_ names: OpenNames) -> Bool {
        guard let first = words.first else { return true }  // "type 👍"
        if isSaying { return !goesOn && !saysWhere(names) }
        return !isAboutTypes(first) && !beginsDescription(first) && !describesText && !namesSomebodysThing && !goesOn && !saysWhere(names) && !saysHow
    }

    // MARK: - A description

    /// What people write all the time, although it begins like a description.
    private static let sayings = [
        ["on", "my", "way"], ["on", "it"], ["in", "a", "meeting"], ["in", "a", "minute"], ["for", "sure"], ["my", "bad"], ["my", "pleasure"], ["up", "to", "you"], ["to", "be", "honest"], ["a", "bit", "late"],
    ]
    private var isSaying: Bool { Self.sayings.contains { words.starts(with: $0) } }

    private static let pointers: Set<String> = ["this", "that", "it", "there", "here"]
    /// With one of these behind them they begin a sentence: "that works for me".
    private static let verbs: Set<String> = [
        "is", "was", "are", "were", "will", "would", "works", "sounds", "looks", "seems", "makes", "goes", "should", "could", "can", "may", "might", "must", "has", "had", "does", "did",
        "isn't", "wasn't", "won't", "doesn't", "didn't", "can't", "depends",
    ]
    private static let openers: Set<String> = [
        "a", "an", "the", "my", "some", "another", "each", "every", "your", "his", "her", "their", "our", "its", "these", "those", "what", "what's", "whatever", "whichever", "something", "anything",
        "everything", "random", "out", "up", "in", "into", "back", "as", "like", "to", "for", "with", "on", "over", "under", "again", "and", "then", "either", "only",
    ]
    private static let parts: Set<String> = ["of", "the", "my", "these", "those", "this", "that", "your", "his", "her", "their", "our"]

    private func beginsDescription(_ first: String) -> Bool {
        if Self.pointers.contains(first) { return words.count < 2 || !Self.verbs.contains(words[1]) }
        if ["all", "both", "half"].contains(first), words.count > 1 { return Self.parts.contains(words[1]) }
        // "Type me a reply", but not "type me too".
        if first == "me", words.count > 1 { return ["a", "an", "the", "some", "something", "another"].contains(words[1]) }
        return Self.openers.contains(first) || words.count == 1 && Self.labels.contains(first)
    }

    /// "Type username" is about a field.
    private static let labels: Set<String> = ["name", "username", "address", "date", "time", "number", "title", "subject", "password"]
    private static let texts: Set<String> = [
        "reply", "response", "answer", "email", "mail", "message", "text", "note", "notes", "letter", "list", "summary", "paragraph", "paragraphs", "sentence", "sentences", "words", "lines", "numbers", "names",
        "essay", "comment", "caption", "description", "explanation", "translation", "bio", "poem", "story", "joke", "apology", "invitation", "instructions", "directions", "feedback", "draft", "code", "function",
        "script", "placeholder", "examples", "questions",
    ]
    /// These begin a sentence of their own just as well: "tests passed", "command not found".
    private static let works: Set<String> = [
        "latex", "equation", "equations", "formula", "proof", "solution", "command", "commands", "query", "regex", "docstring", "tests", "snippet", "title", "headline", "introduction", "intro", "conclusion",
        "outline", "abstract", "version", "rest", "points", "bullets", "haiku", "tweet", "hashtags", "rejection",
    ]
    private static let abouts: Set<String> = ["to", "for", "about", "of", "on", "that", "saying", "with", "explaining", "asking", "telling", "from", "which"]
    /// Behind one of these the noun belongs to a sentence: "got your message", "thanks for the email", "I read the note".
    private static let inSentences: Set<String> = [
        "the", "a", "an", "my", "your", "his", "her", "our", "their", "this", "that", "these", "those", "no", "any", "every", "i", "you", "we", "they", "he", "she", "it", "me", "us", "him", "them", "i'm", "i'll",
        "i've", "for", "to", "of", "in", "on", "at", "by", "from", "with", "about", "without", "is", "are", "was", "were", "be", "will", "can", "can't", "has", "have", "had", "do", "does", "did", "don't", "didn't",
        "got", "get", "see", "saw", "read", "send", "sent", "check", "love", "like", "need", "want", "found", "wrote",
    ]
    private static let mostWordsOfName = 4

    /// "Reply to Anna", "short reply saying no", "a hundred words about cats", "proof that the kernel is a subspace".
    private var describesText: Bool {
        words.prefix(Self.mostWordsOfName).indices.contains { index in
            let isText = Self.texts.contains(words[index])
            guard isText || Self.works.contains(words[index]) && isName(before: index) else { return false }
            return isText && index == 0 || index + 1 < words.count && Self.abouts.contains(words[index + 1])
        }
    }

    /// "Polite reply", "commit message", "thank you email", and nothing behind it.
    private var isNameOfText: Bool {
        guard let last = words.last, words.count <= Self.mostWordsOfName, Self.texts.contains(last) || Self.works.contains(last) else { return false }
        return isName(before: words.count - 1)
    }

    /// Whether the words before this one only say more about it.
    private func isName(before index: Int) -> Bool {
        let thanks = ["thank", "you"], before = words[..<index]
        return Self.inSentences.isDisjoint(with: before.starts(with: thanks) ? before.dropFirst(thanks.count) : before)
    }

    private static let shortForms: Set<String> = [
        "it's", "that's", "he's", "she's", "let's", "who's", "there's", "here's", "where's", "how's", "everyone's", "everything's", "nobody's",
    ]

    /// "Anna's phone number", "today's date".
    private var namesSomebodysThing: Bool { words.count <= 4 && words.dropLast().contains { $0.hasSuffix("'s") && !Self.shortForms.contains($0) } }

    // MARK: - More to do

    private static let next: Set<String> = ["and", "then", "before", "after"]
    private static let deeds: Set<String> = [
        "press", "hit", "send", "click", "enter", "submit", "open", "save", "search", "go", "delete", "select", "copy", "paste", "scroll", "close", "run", "tab", "post", "publish", "put", "add", "replace", "format",
        "underline", "tell", "show", "explain", "check", "change", "turn",
    ]
    private static let keys: Set<String> = ["enter", "return", "tab", "send", "escape", "space"]

    /// "Hello and press enter", "hello press enter", "hello new line goodbye".
    private var goesOn: Bool {
        zip(words, words.dropFirst()).contains { word, following in
            Self.next.contains(word) && (Self.deeds.contains(following) || following == "then") || ["press", "hit"].contains(word) && Self.keys.contains(following)
                || word == "new" && ["line", "paragraph"].contains(following) || word == "into"
        } || words.contains("newline")
    }

    private static let places: Set<String> = [
        "field", "fields", "box", "bar", "cell", "cells", "line", "lines", "form", "window", "document", "doc", "page", "terminal", "console", "search", "title", "subject", "app", "browser", "tab", "column", "row",
        "footer", "header", "editor", "comment", "comments", "chat", "note", "file", "input", "textbox", "table", "spreadsheet", "sheet", "slide", "bottom", "top", "end", "beginning", "start", "cursor", "body",
        "caption", "message", "email", "channel", "thread", "area", "section", "blank", "blanks", "gap", "prompt", "dialog", "popup", "sidebar", "panel",
    ]
    private static let before: Set<String> = ["in", "on", "onto", "at", "to", "under", "inside", "below", "above", "beside", "after", "before", "over", "as"]
    /// So many words behind "in" can be the place: "in the first empty cell".
    private static let longestPlace = 4
    private static let beings: Set<String> = ["am", "are", "is", "be", "was", "were", "i'm", "we're", "they're", "you're", "he's", "she's", "it's", "get", "gets", "come", "comes", "stay", "right", "over", "up"]

    /// "Hello in the search bar", "hello in the chat with Anna", "hello in Notes", "hello here", "hello in there".
    private func saysWhere(_ names: OpenNames) -> Bool {
        guard let last = words.last, words.count > 1 else { return false }
        let isIn = words.count > 2 && words[words.count - 2] == "in"
        if last == "here" || last == "there" && isIn { return !Self.beings.contains(words[words.count - (isIn ? 3 : 2)]) }
        let starts = words.indices.dropFirst().filter { Self.before.contains(words[$0]) }
        if starts.contains(where: { words[($0 + 1)...].prefix(Self.longestPlace).contains(where: Self.places.contains) }) { return true }
        guard let index = starts.last, index < words.count - 1 else { return false }
        return names.apps().contains { $0.words.elementsEqual(words[(index + 1)...]) }
    }

    private static let ways: Set<String> = [
        "french", "spanish", "german", "italian", "portuguese", "chinese", "japanese", "korean", "russian", "arabic", "hindi", "latin", "greek", "dutch", "polish", "turkish", "english", "caps", "uppercase",
        "lowercase", "capitals", "bold", "italics", "italic", "quotes", "parentheses", "brackets", "latex", "markdown", "python", "swift",
    ]
    private static let fits: Set<String> = ["works", "work", "fine", "good", "great", "perfect", "enough", "better", "easier", "okay", "ok", "it", "this", "that"]

    /// "Good morning in Spanish", "hello in all caps", "hello ten times". Whether "please" and "for me" are said to Wisp or belong to the text, nobody can tell.
    private var saysHow: Bool {
        guard let last = words.last, words.count > 1 else { return false }
        if ["times", "twice", "please", "slowly", "quickly"].contains(last) { return true }
        if words.count > 2, words.suffix(2) == ["for", "me"] { return !Self.fits.contains(words[words.count - 3]) }
        return words.count > 2 && words.suffix(4).contains("in") && (Self.ways.contains(last) || words.suffix(2) == ["capital", "letters"])
    }

    // MARK: - A question

    /// "Type error in line five", "type 2 diabetes", "type I and type II errors", "type unknown vs any".
    private func isAboutTypes(_ first: String) -> Bool {
        if Self.aboutTypes.contains(first) || words.contains("type") || words.count > 1 && Self.versus.contains(words[1]) { return true }
        guard Self.numbers.contains(first) else { return false }
        return words.first { !Self.numbers.contains($0) && !Self.versus.contains($0) && !["and", "or"].contains($0) }.map(Self.numbered.contains) ?? false
    }

    private static let versus: Set<String> = ["vs", "versus"], numbers: Set<String> = ["1", "2", "3", "4", "i", "ii", "iii", "iv", "one", "two", "three"]
    private static let numbered: Set<String> = ["error", "errors", "diabetes", "diabetic", "diabetics"]
    private static let aboutTypes: Set<String> = [
        "of", "error", "errors", "mismatch", "checker", "checking", "check", "inference", "annotation", "annotations", "hint", "hints", "alias", "aliases", "parameter", "parameters", "system", "systems", "safety",
        "conversion", "casting", "class", "classes", "theory", "declaration", "declarations", "definition", "definitions", "erasure", "guard", "guards", "variable", "variables", "constructor", "signature", "family", "scale", "ahead",
        "instantiation", "argument", "arguments", "assertion", "predicate", "expected",
    ]
}
