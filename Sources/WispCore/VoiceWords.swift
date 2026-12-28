/// How somebody wants the answers from now on.
public enum VoiceWish: Equatable, Sendable {
    case write, speak
}

/// Finds "write your answers" and "talk to me again". Only a whole sentence counts: "write the answers into Notes" is for Claude, and so
/// is "don't talk", which may be meant for this moment only. English, as all sentences that Wisp understands by itself.
///
/// "Write the answers" and "write your answer" are not here: with a worksheet or a form in front, that is something to do.
public enum VoiceWords {
    private static let asking = ["", "can you ", "could you ", "would you ", "you can ", "just "]
    private static let ending = ["", " from now on", " instead", " now"]
    private static let switchNames = ["speak answers", "speak your answers", "speaking answers"]

    /// These name the voice, so they can mean nothing else.
    private static let plain: [(VoiceWish, [String])] = [
        (.write, [
            "write instead of talking", "write instead of speaking", "answer in writing", "show your answers in writing", "don't speak your answers",
            "don't say your answers out loud", "stop speaking your answers", "stop saying your answers", "stop reading your answers out loud",
        ] + switchNames.flatMap { ["turn off \($0)", "turn \($0) off", "\($0) off"] }),
        (.speak, ["talk to me again", "speak to me again", "use your voice again"]
            + switchNames.flatMap { ["turn on \($0)", "turn \($0) on", "\($0) on"] }),
    ]
    /// These may also be meant for the sheet in front, or for the last answer.
    private static let vague: [(VoiceWish, [String])] = [
        (.write, ["write your answers"]),
        (.speak, [
            "talk again", "speak again", "start talking again", "start speaking again", "speak your answers", "speak your answers again",
            "say your answers", "say your answers again", "say your answers out loud", "read your answers out loud", "answer out loud",
            "answer out loud again", "answer aloud", "stop writing your answers", "don't write your answers",
        ]),
    ]

    private static let known = sentences(plain).merging(sentences(vague)) { first, _ in first }
    private static let vagueSentences = Set(sentences(vague).keys)

    private static func sentences(_ wishes: [(VoiceWish, [String])]) -> [String: VoiceWish] {
        let all = wishes.flatMap { wish, bases in
            bases.flatMap { base in asking.flatMap { start in ending.map { (start + base + $0, wish) } } }
        }
        return Dictionary(all) { first, _ in first }
    }

    private static func words(of sentence: String) -> String { TutorWords.core(of: sentence).joined(separator: " ") }

    public static func wish(in sentence: String) -> VoiceWish? { known[words(of: sentence)] }

    /// Whether it is a wish only if it changes something. While Wisp talks anyway, "speak again" means "say that once more".
    public static func mayMeanSomethingElse(_ sentence: String) -> Bool { vagueSentences.contains(words(of: sentence)) }

    /// Whether a sentence that is still being said is a wish, or can become one with more words.
    public static func mayBecomeWish(_ soFar: String) -> Bool {
        let words = words(of: soFar)
        return known.keys.contains { $0.hasPrefix(words) }
    }

    /// Whether so much of one was said that the rest may come: "stop speaking" goes on with "your answers". A bare "stop" waits for nothing.
    public static func isBegun(_ soFar: String) -> Bool { words(of: soFar).contains(" ") && mayBecomeWish(soFar) }
}
