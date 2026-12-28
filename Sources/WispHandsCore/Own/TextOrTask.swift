/// Whether the words after "type" are the text itself, or say what kind of text it should be and what comes next.
struct TextOrTask {
    /// In small letters, with their apostrophes.
    private let words: [String]

    init(_ text: String) {
        words = text.lowercased().replacingOccurrences(of: "’", with: "'").split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
    }

    func isText(among names: OpenNames) -> Bool {
        guard let first = words.first else { return true }  // "type 👍"
        return !Self.aboutTypes.contains(first) && !beginsDescription(first) && !describesText && !namesSomebodysThing && !goesOn && !saysWhere(names) && !saysHow
    }

    /// "Type that" can go on with "works for me".
    var mayStillBeText: Bool { words.count == 1 && Self.pointers.contains(words[0]) }

    // MARK: - A description

    private static let pointers: Set<String> = ["this", "that", "it", "there", "here"]
    /// With one of these behind them they begin a sentence: "that works for me".
    private static let verbs: Set<String> = [
        "is", "was", "are", "were", "will", "would", "works", "sounds", "looks", "seems", "makes", "goes", "should", "could", "can", "may", "might", "must", "has", "had", "does", "did",
        "isn't", "wasn't", "won't", "doesn't", "didn't", "can't", "depends",
    ]
    private static let openers: Set<String> = [
        "a", "an", "the", "my", "some", "another", "each", "every", "your", "his", "her", "their", "our", "its", "these", "those", "what", "whatever", "whichever", "something", "anything",
        "everything", "out", "up", "in", "into", "back", "as", "like", "to", "for", "with", "on", "over", "under", "again", "both", "either", "only", "one's",
    ]
    private static let parts: Set<String> = ["of", "the", "my", "these", "those", "this", "that", "your", "his", "her", "their", "our"]

    private func beginsDescription(_ first: String) -> Bool {
        if Self.pointers.contains(first) { return words.count < 2 || !Self.verbs.contains(words[1]) }
        if ["all", "both", "half"].contains(first), words.count > 1 { return Self.parts.contains(words[1]) }
        return Self.openers.contains(first)
    }

    private static let texts: Set<String> = [
        "reply", "response", "answer", "email", "mail", "message", "text", "note", "notes", "letter", "list", "summary", "paragraph", "sentence", "essay", "comment", "caption", "description",
        "explanation", "translation", "bio", "poem", "story", "joke", "apology", "invitation", "instructions", "directions", "feedback", "draft", "code", "function", "script", "placeholder",
    ]
    private static let abouts: Set<String> = ["to", "for", "about", "of", "that", "saying", "with", "explaining", "asking", "telling", "from", "which"]

    /// "Reply to Anna", "short reply saying no", "quick note for Anna".
    private var describesText: Bool {
        guard let index = words.prefix(3).firstIndex(where: Self.texts.contains) else { return false }
        return index == 0 || index + 1 < words.count && Self.abouts.contains(words[index + 1])
    }

    private static let shortForms: Set<String> = [
        "it's", "that's", "he's", "she's", "let's", "what's", "who's", "there's", "here's", "where's", "how's", "everyone's", "everything's", "nobody's", "one's", "today's",
    ]

    /// "Anna's phone number".
    private var namesSomebodysThing: Bool { words.count <= 4 && words.dropLast().contains { $0.hasSuffix("'s") && !Self.shortForms.contains($0) } }

    // MARK: - More to do

    private static let next: Set<String> = ["and", "then", "before", "after"]
    private static let deeds: Set<String> = [
        "press", "hit", "send", "click", "enter", "submit", "open", "save", "search", "go", "delete", "select", "copy", "paste", "scroll", "close", "run", "tab", "post", "publish", "put", "add", "replace", "format", "underline",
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
    private static let before: Set<String> = ["in", "into", "on", "onto", "at", "to", "under", "inside", "below", "above", "beside", "after", "before", "over", "as"]
    /// Of the words from "in" to the place.
    private static let longestPlace = 6
    private static let beings: Set<String> = ["am", "are", "is", "be", "was", "were", "i'm", "we're", "they're", "you're", "he's", "she's", "it's", "get", "gets", "come", "comes", "stay", "right", "over", "up"]

    /// "Hello in the search bar", "hello in Notes", "hello here".
    private func saysWhere(_ names: OpenNames) -> Bool {
        guard let last = words.last, words.count > 1 else { return false }
        if last == "here" { return !Self.beings.contains(words[words.count - 2]) }
        guard let index = words.dropLast().lastIndex(where: Self.before.contains), index > 0, words.count - index <= Self.longestPlace else { return false }
        let place = words[(index + 1)...]
        return Self.places.contains(last) || names.apps().contains { $0.words.elementsEqual(place) }
    }

    private static let ways: Set<String> = [
        "french", "spanish", "german", "italian", "portuguese", "chinese", "japanese", "korean", "russian", "arabic", "hindi", "latin", "greek", "dutch", "polish", "turkish", "english", "caps", "uppercase",
        "lowercase", "capitals", "bold", "italics", "italic", "quotes", "parentheses", "brackets", "latex", "markdown", "python", "swift",
    ]

    /// "Good morning in Spanish", "hello in all caps".
    private var saysHow: Bool {
        guard let last = words.last, words.count > 2, Self.ways.contains(last) || words.suffix(2) == ["capital", "letters"] else { return false }
        return words.suffix(4).contains("in")
    }

    // MARK: - A question

    /// "Type error in line five", "type of element".
    private static let aboutTypes: Set<String> = [
        "of", "error", "errors", "mismatch", "checker", "checking", "check", "inference", "annotation", "annotations", "hint", "hints", "alias", "aliases", "parameter", "parameters", "system", "systems", "safety",
        "conversion", "casting", "class", "classes", "theory", "declaration", "declarations", "definition", "definitions", "erasure", "guard", "guards", "variable", "variables", "constructor", "signature", "family",
    ]
}
