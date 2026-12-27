/// What a sentence asks of the tutor, if it asks for nothing else.
public enum TutorWish: Equatable, Sendable {
    /// The next rung.
    case next
    /// All that is left.
    case rest
    /// All that is left, and no hints from now on.
    case answers
    case mode(isOn: Bool)

    /// Whoever says this does not want to be held back.
    public var isForAll: Bool { self == .rest || self == .answers }
}

/// Finds the few sentences that Wisp understands by itself. Only a whole sentence counts: "show me where Save is" is a question.
/// The sentences are English. In any other language Claude hears the wish, with a note about what was held back.
public enum TutorWords {
    private static let hints = ["hint", "a hint", "another hint", "next hint", "the next hint", "one more hint"]
    private static let answers = ["the answer", "the solution", "the rest"]
    private static let asking = ["give me", "can i have", "can i get", "could i have", "can you give me", "could you give me"]
    private static let demanding = ["show me", "tell me", "give me", "just show me", "just tell me", "just give me", "can you show me"]
    /// Speech recognition likes to hear a royal house in "tutor".
    private static let modes = ["tutor mode", "tudor mode", "hints first", "hint first"]

    private static let wishes: [(TutorWish, [String])] = [
        (.next, hints + pairs(asking, hints.filter { $0 != "hint" && $0 != "next hint" })),
        (.next, ["i'm stuck", "i am stuck", "im stuck", "i'm still stuck", "i am still stuck"]),
        (.rest, ["show me", "just show me", "just tell me", "i give up"] + pairs(demanding, answers)),
        (.answers, ["just give me answers", "just give me the answers"]),
        (.mode(isOn: true), ["hints first", "hint first"] + modes.flatMap { ["\($0) on", "turn \($0) on", "turn on \($0)", "start \($0)"] }),
        (.mode(isOn: false), modes.flatMap { ["\($0) off", "turn \($0) off", "turn off \($0)", "stop \($0)"] }),
    ]
    private static let known = Dictionary(uniqueKeysWithValues: wishes.flatMap { wish, sentences in sentences.map { ($0, wish) } })

    /// Whoever says one of these has had a hint before. "I'm stuck" can be about the next problem.
    private static let goingOn: Set<String> = ["another", "next", "more", "rest", "still"]
    private static let replies: Set<String> = ["show me", "just show me"]
    /// Said around a sentence without meaning anything.
    private static let politeness: Set<String> = [
        "please", "wisp", "hey", "ok", "okay", "um", "uh", "so", "well", "yes", "yeah", "thanks",
    ]

    public static func wish(in sentence: String) -> TutorWish? { known[core(of: sentence).joined(separator: " ")] }

    /// Whether a sentence that is still being said is a wish, or can become one with more words.
    public static func mayBecomeWish(_ soFar: String) -> Bool {
        let words = core(of: soFar).joined(separator: " ")
        return known.keys.contains { $0.hasPrefix(words) }
    }

    /// Whether a wish can only be about the last hint.
    public static func goesOn(_ sentence: String) -> Bool {
        let words = core(of: sentence)
        return words.contains(where: goingOn.contains) || replies.contains(words.joined(separator: " "))
    }

    /// Whether a sentence that is still being said can only become a question for Claude. It is when it began like a question, or when it
    /// has more words than any wish. When in doubt it is not: "what is the exact" may go on with "LaTeX for this board".
    public static func isSomethingElse(_ soFar: String) -> Bool {
        let words = core(of: soFar).filter { !politeness.contains($0) }
        guard let first = words.first, words.allSatisfy({ !forWisp.contains($0) }), !RememberWords.mayBecomeWish(soFar) else { return false }
        return words.count > longestWish || (words.count >= clearQuestion && questions.contains(first))
    }

    private static let longestWish = known.keys.map { $0.split(separator: " ").count }.max() ?? 0
    private static let clearQuestion = 4
    private static let questions: Set<String> = [
        "what", "what's", "whats", "why", "how", "when", "who", "which", "is", "are", "does", "do", "did", "should", "if",
    ]
    /// Words of the other sentences that Wisp answers by itself, and what is heard for "LaTeX".
    private static let forWisp: Set<String> = [
        "latex", "latek", "latech", "lateck", "la", "lay", "law", "tex", "tech", "tek", "copy", "clipboard", "board", "boards", "shelf", "bring",
        "reopen", "open", "show", "exact", "correct", "raw",
    ]

    private static func pairs(_ starts: [String], _ ends: [String]) -> [String] {
        starts.flatMap { start in ends.map { "\(start) \($0)" } }
    }

    /// The words of a sentence in small letters, without what is only polite.
    private static func core(of sentence: String) -> ArraySlice<String> {
        let words = sentence.lowercased().replacing("\u{2019}", with: "'")
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
        let start = words.drop(while: politeness.contains)
        return start.prefix(start.reversed().drop(while: politeness.contains).count)
    }
}
