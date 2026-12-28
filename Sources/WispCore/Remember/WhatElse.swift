/// Finds where a sentence stops being a wish to remember and asks for something now: "remember that I use Arc, how do I open it".
/// The recognizer leaves out commas and question marks, so the words decide. When in doubt it does ask for something, because a question
/// that is kept instead of answered would go along with everything from then on.
enum WhatElse {
    static let connectors: Set<String> = ["and", "then", "so", "but", "now"]
    private static let fillers = connectors.union(["also", "please", "just", "or"])

    /// How many words come before that. Nil when there is nothing of the kind.
    /// - Parameter isStanding: It is a wish for how Wisp answers, which can go on with "and keep it short".
    static func start(in clause: SaidWords, isStanding: Bool) -> Int? {
        let words = Array(clause.words), small = clause.small
        // "When I select code, explain it": what comes after the first comma is the wish itself.
        let isCondition = isStanding && conditions.contains(small.first ?? "")
        let ownPart = isCondition ? words.indices.dropFirst().first { words[$0].pause == .comma } : nil
        return words.indices.first { index in
            if index > 0, words[index].pause == .question { return true }
            if isQuestionAnywhere(small[index...]) { return !isAside(small[index...], isAsked: clause.isAsked) }
            guard index > 0, let joint = Joint(at: index, in: words) else { return false }
            let rest = words[index...].drop { fillers.contains($0.small) }
            guard let first = rest.first else { return false }
            if isQuestion(rest.map(\.small)[...], after: joint, isAsked: clause.isAsked) { return true }
            // "I use Slack, Mail and Notes" names apps.
            guard index != ownPart, !(joint == .comma && first.isCapital) else { return false }
            return isRequest(rest, isStanding: isStanding)
        }
    }

    private static let conditions: Set<String> = ["when", "whenever", "if", "after", "before", "once"]

    /// What two parts of a sentence are held together by.
    private enum Joint {
        case word, comma, stop

        init?(at index: Int, in words: [SaidWords.Word]) {
            switch words[index].pause {
            case .comma: self = .comma
            case .afterLetter, .stop, .question: self = .stop
            case .none:
                guard connectors.contains(words[index - 1].small) else { return nil }
                self = .word
            }
        }
    }

    // MARK: - Questions

    private static let helpers: Set<String> = [
        "is", "are", "was", "were", "do", "does", "did", "can", "could", "will", "would", "should", "shall", "may", "might", "have", "has",
        "isn't", "aren't", "don't", "doesn't", "didn't", "can't", "couldn't", "won't", "wouldn't",
    ]
    /// Questions wherever they stand: a word, and what has to come after it.
    private static let anywhere: [String: Set<String>] = [
        "what": helpers, "how": helpers, "why": helpers, "where": helpers, "when": helpers, "which": ["of"], "is": ["there"], "are": ["there"],
        "can": ["you"], "could": ["you"], "would": ["you"], "do": ["you"],
    ]
    private static let shortQuestions: Set<String> = ["what's", "how's", "where's"]
    private static let questionWords: Set<String> = ["what", "how", "why", "where", "whose", "what's", "how's", "where's", "who's"]
    private static let people: Set<String> = ["i", "you", "it", "this", "that", "there", "he", "she", "we", "they"]
    private static let subjects = people.union(["the", "my", "your", "a", "an", "these", "those", "any", "anybody", "anyone", "someone", "somebody"])

    private static func isQuestionAnywhere(_ rest: ArraySlice<String>) -> Bool {
        guard let first = rest.first else { return false }
        return shortQuestions.contains(first) || anywhere[first].map { next in rest.dropFirst().first.map(next.contains) ?? false } ?? false
    }

    private static func isQuestion(_ rest: ArraySlice<String>, after joint: Joint, isAsked: Bool) -> Bool {
        guard let first = rest.first else { return false }
        if questionWords.contains(first) { return true }
        let next = rest.dropFirst().first
        if first == "who" || first == "which" { return !isAside(rest, isAsked: isAsked) }
        guard helpers.contains(first), let next else { return false }
        // "Anna is my sister and is my boss."
        return (joint == .word ? people : subjects).contains(next)
    }

    private static let asideVerbs: Set<String> = ["is", "are", "was", "were", "has", "lives", "works", "likes", "means", "goes", "i", "we", "my"]

    /// "Anna, who is a doctor" and "Arc, which I like" say more about somebody or something.
    private static func isAside(_ rest: ArraySlice<String>, isAsked: Bool) -> Bool {
        guard !isAsked, rest.first == "who" || rest.first == "which", let next = rest.dropFirst().first, asideVerbs.contains(next) else { return false }
        return rest.dropFirst(2).first.map { !people.contains($0) && $0 != "the" } ?? false
    }

    // MARK: - Things to do

    /// Nobody says these of themselves.
    private static let commands: Set<String> = [
        "open", "close", "add", "find", "show", "tell", "explain", "help", "click", "delete", "remove", "install", "download", "upload", "search",
        "look", "check", "compare", "translate", "summarize", "summarise", "type", "paste", "insert", "scroll", "select", "highlight", "fix",
        "rename", "print", "save", "move", "send", "call", "email", "mail", "text", "remind", "schedule", "book", "buy", "order", "prove", "solve",
        "compute", "calculate", "plot", "sketch", "sort", "fill", "turn", "switch", "create", "zoom", "undo", "redo", "mark", "point", "let", "let's",
        "describe", "suggest", "recommend", "define", "correct", "test", "pick", "choose", "quit", "launch", "change", "enable", "disable", "submit",
        "post", "copy", "give", "answer", "reply",
    ]
    /// "I read and write French" is no request, "and write it down" is one.
    private static let everyday: Set<String> = [
        "write", "read", "play", "draw", "go", "take", "get", "use", "make", "put", "do", "run", "start", "stop", "set", "keep", "try", "see",
        "finish", "watch", "bring", "say", "sign", "spell", "skip",
    ]
    private static let alone: Set<String> = ["continue", "stop", "proceed", "help"]
    private static let pointing: Set<String> = ["the", "this", "that", "it", "these", "those", "them"]
    private static let near = pointing.union(["me", "him", "her", "a", "an", "my"])

    private static func isRequest(_ rest: ArraySlice<SaidWords.Word>, isStanding: Bool) -> Bool {
        guard let verb = rest.first?.small else { return false }
        guard let next = rest.dropFirst().first else { return alone.contains(verb) }
        guard next.pause == .none, !connectors.contains(next.small) else { return false }
        // "And tell me what a kernel is" is for now, whatever came before it.
        if isStanding, StyleWords.goesOn(with: verb), verb != "tell" {
            return !StyleWords.manner.contains(verb) && rest.dropFirst().prefix(2).contains { pointing.contains($0.small) }
        }
        return commands.contains(verb) || (everyday.contains(verb) && near.contains(next.small))
    }
}
