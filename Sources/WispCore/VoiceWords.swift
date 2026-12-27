/// How somebody wants the answers from now on.
public enum VoiceWish: Equatable, Sendable {
    case write, speak
}

/// Finds "write your answers" and "talk to me again". Only a whole sentence counts: "write the answers into Notes" is for Claude, and so
/// is "don't talk", which may be meant for this moment only. English, as all sentences that Wisp understands by itself.
public enum VoiceWords {
    private static let asking = ["", "can you ", "could you ", "would you ", "you can ", "just "]
    private static let ending = ["", " from now on", " instead", " now"]
    private static let switchNames = ["speak answers", "speak your answers", "speaking answers"]

    private static let writing = [
        "write your answers", "write your answer", "write your answers down", "write the answers", "write me your answers", "write instead of talking",
        "write instead of speaking", "answer in writing", "show your answers in writing", "don't speak your answers", "don't say your answers out loud",
        "stop speaking your answers", "stop saying your answers", "stop reading your answers out loud",
    ] + switchNames.flatMap { ["turn off \($0)", "turn \($0) off", "\($0) off"] }

    private static let talking = [
        "talk to me again", "talk again", "speak to me again", "speak again", "start talking again", "start speaking again", "use your voice again",
        "speak your answers", "speak the answers", "speak your answers again", "say your answers", "say your answers out loud", "say your answers again",
        "read your answers out loud", "answer out loud", "answer out loud again", "answer aloud",
    ] + switchNames.flatMap { ["turn on \($0)", "turn \($0) on", "\($0) on"] }

    private static let known: [String: VoiceWish] = {
        let wishes = writing.map { ($0, VoiceWish.write) } + talking.map { ($0, VoiceWish.speak) }
        let sentences = wishes.flatMap { base, wish in asking.flatMap { start in ending.map { (start + base + $0, wish) } } }
        return Dictionary(sentences) { first, _ in first }
    }()

    public static func wish(in sentence: String) -> VoiceWish? { known[TutorWords.core(of: sentence).joined(separator: " ")] }

    /// Whether a sentence that is still being said is a wish, or can become one with more words.
    public static func mayBecomeWish(_ soFar: String) -> Bool {
        let words = TutorWords.core(of: soFar).joined(separator: " ")
        return known.keys.contains { $0.hasPrefix(words) }
    }
}
