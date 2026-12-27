/// What a sentence asks of the tutor, if it asks for nothing else.
public enum TutorWish: Equatable, Sendable {
    /// The next rung.
    case next
    /// All that is left.
    case rest
    case mode(isOn: Bool)
}

/// Finds the few sentences that Wisp understands by itself. Only a whole sentence counts: "show me where Save is" is a question.
/// The sentences are English. In any other language Claude hears the wish, with a note about what was held back.
public enum TutorWords {
    private static let wishes: [(TutorWish, [String])] = [
        (.next, [
            "hint", "a hint", "another hint", "next hint", "the next hint", "one more hint", "give me a hint", "give me another hint",
            "i'm stuck", "i am stuck", "im stuck", "i'm still stuck",
        ]),
        (.rest, [
            "show me", "show me the answer", "show me the solution", "show me the rest", "just show me", "just tell me", "just tell me the answer",
            "tell me the answer", "give me the answer", "i give up",
        ]),
        // Speech recognition likes to hear a royal house in "tutor".
        (.mode(isOn: true), ["tutor mode on", "turn tutor mode on", "turn on tutor mode", "tudor mode on", "hints first", "hint first"]),
        (.mode(isOn: false), [
            "tutor mode off", "turn tutor mode off", "turn off tutor mode", "tudor mode off", "just give me answers", "just give me the answers",
        ]),
    ]
    private static let known = Dictionary(uniqueKeysWithValues: wishes.flatMap { wish, sentences in sentences.map { ($0, wish) } })
    /// Said around a sentence without meaning anything.
    private static let politeness: Set<String> = [
        "please", "wisp", "hey", "ok", "okay", "um", "uh", "so", "well", "yes", "yeah", "thanks",
    ]

    public static func wish(in sentence: String) -> TutorWish? {
        let words = sentence.lowercased().replacing("\u{2019}", with: "'")
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" }.map(String.init)
        let start = words.drop(while: politeness.contains)
        let count = start.reversed().drop(while: politeness.contains).count
        return known[start.prefix(count).joined(separator: " ")]
    }
}
