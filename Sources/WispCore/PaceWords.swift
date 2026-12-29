/// What somebody wants of the voice: another pace from now on, or its last answer once more.
public enum PaceWish: Equatable, Sendable {
    case slower, faster, again
}

/// Finds "speak slower", "you talk too fast" and "say that again". Only a whole sentence counts: "speak slower than him" is for Claude. English, as all sentences
/// that Wisp understands by itself.
public enum PaceWords {
    private static let asking = ["", "can you ", "could you ", "would you ", "you can ", "just "]
    private static let ending = ["", " now", " from now on"]
    private static let much = ["", "a bit ", "a little ", "a little bit ", "even ", "much "]
    private static let talking = ["speak", "talk"]
    private static let speaking = ["you speak", "you talk", "you're speaking", "you're talking", "you are speaking", "you are talking"]

    /// These name the voice, so they can mean nothing else.
    private static let plain: [(PaceWish, [String])] = [
        (.slower, talking.flatMap { talk in much.flatMap { ["\(talk) \($0)slower", "\(talk) \($0)more slowly"] } + ["\(talk) slowly"] }
            + speaking.flatMap { ["\($0) too fast", "\($0) too quickly"] }),
        (.faster, talking.flatMap { talk in much.flatMap { ["\(talk) \($0)faster", "\(talk) \($0)more quickly"] } + ["\(talk) quickly"] }
            + speaking.flatMap { ["\($0) too slow", "\($0) too slowly"] }),
        (.again, ["say", "repeat"].flatMap { say in ["that", "it"].flatMap { ["\(say) \($0) again", "\(say) \($0) once more", "\(say) \($0) one more time"] } }
            + ["repeat that", "repeat it", "repeat your answer", "repeat what you said", "repeat what you just said", "what did you say", "what did you just say"]),
    ]
    /// With something in front that moves, they are about that.
    private static let vague: [(PaceWish, [String])] = [
        (.slower, much.dropLast().map { $0 + "slower" } + ["slow down", "slow down a bit", "slow down a little"]),
        (.faster, much.dropLast().map { $0 + "faster" } + ["speed up", "speed up a bit", "speed up a little"]),
        (.again, ["show me again", "show me that again", "show it to me again", "show it again", "show that again", "show it once more", "where was that", "where was that again"]),
    ]

    private static let known = sentences(plain).merging(sentences(vague)) { first, _ in first }
    private static let vagueSentences = Set(sentences(vague).keys)

    private static func sentences(_ wishes: [(PaceWish, [String])]) -> [String: PaceWish] {
        let all = wishes.flatMap { wish, bases in bases.flatMap { base in asking.flatMap { start in ending.map { (start + base + $0, wish) } } } }
        return Dictionary(all) { first, _ in first }
    }

    private static func words(of sentence: String) -> String { TutorWords.core(of: sentence).joined(separator: " ") }

    public static func wish(in sentence: String) -> PaceWish? { known[words(of: sentence)] }

    /// Whether it does not say that the voice is meant.
    public static func isVague(_ sentence: String) -> Bool { vagueSentences.contains(words(of: sentence)) }

    /// Whether a sentence that is still being said is a wish, or can become one with more words.
    public static func mayBecomeWish(_ soFar: String) -> Bool {
        let words = words(of: soFar)
        return known.keys.contains { $0.hasPrefix(words) }
    }

    /// The same for another pace alone.
    public static func mayChangePace(_ soFar: String) -> Bool {
        let words = words(of: soFar)
        return known.contains { $0.value != .again && $0.key.hasPrefix(words) }
    }
}
