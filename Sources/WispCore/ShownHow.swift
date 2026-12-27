import Foundation

/// What Wisp has just shown on the screen, so that the person can hand it over without saying it again.
public struct ShownHow: Equatable, Sendable {
    /// Later, "do it for me" probably means something else.
    public static let lifetime: Duration = .seconds(180)

    /// In the person's words.
    public let question: String
    /// Only what was spoken.
    public let answer: String
    /// The names on the marks, in the order they were drawn. Not where they were: by now that is out of date.
    public let labels: [String]
    /// The app that was in front. Nil when that is not known.
    public let app: String?
    public let shownAt: ContinuousClock.Instant

    public init(question: String, answer: String, labels: [String], app: String?, at shownAt: ContinuousClock.Instant) {
        self.question = question
        self.answer = answer
        self.labels = labels.filter { !$0.allSatisfy(\.isWhitespace) }
        self.app = app
        self.shownAt = shownAt
    }

    public func isFresh(at now: ContinuousClock.Instant) -> Bool { shownAt.duration(to: now) < Self.lifetime }
}

/// Decides whether somebody asked how to do something, as opposed to what it is or why. Only then is there something that
/// Wisp could do for them. When in doubt it says no: the words "do it for me" still work.
///
/// Hand it the person's own words, never text from a screen or an answer.
public enum HowTo {
    private static let starts = phrases(
        ["how", "where"], ["do", "can", "could", "should", "would"], ["i", "we", "you"]
    ) + phrases(["how", "where"], ["i", "we", "you"], ["can", "could", "should"]) + [
        ["how", "to"], ["howd", "i"], ["howd", "you"], ["where", "is"], ["where", "are"], ["wheres"], ["show", "me", "how"],
        ["help", "me", "to"], ["help", "me"],
    ]
    /// What follows "help me" when it is not a verb.
    private static let afterHelp: Set<String> = [
        "with", "out", "here", "now", "again", "on", "in", "by", "for", "a", "an", "the", "this", "that", "these", "my", "and", "please",
    ]
    /// Done in the head and not on the Mac.
    private static let thinking: Set<String> = [
        "prove", "know", "tell", "understand", "solve", "derive", "compute", "think", "explain", "interpret", "pronounce", "spell",
    ]
    /// "How do I show hidden files" is about the Mac, "how do I show that the sum is direct" is not.
    private static let thoughts = [["show", "that"], ["see", "that"], ["get", "from"]]
    /// Whoever talks about these wants to follow an argument.
    private static let argument: Set<String> = [
        "proof", "proofs", "theorem", "lemma", "corollary", "hypothesis", "assumption", "definition", "mistake",
    ]

    public static func isAsked(in question: String) -> Bool {
        let words = question.spokenWords
        guard argument.isDisjoint(with: words) else { return false }
        return words.indices.contains { index in
            starts.contains { words[index...].starts(with: $0) && isAction(words[(index + $0.count)...], after: $0) }
        }
    }

    private static func isAction(_ rest: ArraySlice<String>, after start: [String]) -> Bool {
        guard let first = rest.first else { return start != ["help", "me"] }
        if start.first == "help", afterHelp.contains(first) { return false }
        return !thinking.contains(first) && !thoughts.contains(where: rest.starts(with:))
    }

    private static func phrases(_ first: [String], _ second: [String], _ third: [String]) -> [[String]] {
        first.flatMap { one in second.flatMap { two in third.map { [one, two, $0] } } }
    }
}

extension String {
    /// In small letters, without punctuation. "Where's" is one word.
    var spokenWords: [String] {
        lowercased().filter { $0 != "'" && $0 != "’" }.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
