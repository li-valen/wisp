/// How much of what was shown the person hands over.
public enum HandoverScope: Equatable, Sendable {
    case all
    case nextStep
}

/// Recognizes "do it for me". It has to be the whole sentence, apart from words such as "okay" and "please": anything more
/// is a question of its own, and Claude gets that as it is.
///
/// Hand it the person's own words, never text from a screen or an answer.
public enum HandoverWords {
    /// What the slip says, and what is asked when it is clicked.
    public static let onTheSlip = "Do it for me"

    private static let all = sentences(
        "do it", "do that", "do it all", "do all of it", "do all of that", "do the whole thing", "do everything", "do the rest"
    )
    private static let nextStep = sentences(
        "do the next step", "do the first step", "do the next one", "do the first one", "do the next", "do one step", "do step one"
    )
    private static let openings = sentences(
        "can you", "could you", "would you", "will you", "you can", "you", "go ahead and", "go on and", "i want you to", "id like you to"
    )
    /// These change nothing, wherever they stand.
    private static let empty: Set<String> = ["please", "just", "only", "um", "uh", "wisp"]
    private static let before: Set<String> = [
        "ok", "okay", "yes", "yeah", "yep", "sure", "no", "hey", "so", "well", "and", "now", "then", "alright", "right", "great", "good",
        "cool", "perfect", "thanks", "thank", "oh", "actually",
    ]
    private static let after: Set<String> = ["now", "then", "thanks", "ok", "okay", "right"]

    /// Nil if the sentence is anything else.
    public static func scope(of sentence: String) -> HandoverScope? {
        let words = core(of: sentence.spokenWords.filter { !empty.contains($0) })
        if all.contains(words) { return .all }
        return nextStep.contains(words) ? .nextStep : nil
    }

    private static func core(of words: [String]) -> [String] {
        var rest = withoutOpening(words[...])
        while let last = rest.last, after.contains(last) { rest = rest.dropLast() }
        return Array(rest.suffix(2) == ["for", "me"] ? rest.dropLast(2) : rest)
    }

    /// "Okay, can you go ahead and do it" is "do it".
    private static func withoutOpening(_ words: ArraySlice<String>) -> ArraySlice<String> {
        if let first = words.first, before.contains(first) { return withoutOpening(words.dropFirst()) }
        guard let opening = openings.first(where: words.starts(with:)) else { return words }
        return withoutOpening(words.dropFirst(opening.count))
    }

    private static func sentences(_ texts: String...) -> [[String]] { texts.map(\.spokenWords) }
}

extension String {
    /// In small letters, without punctuation. "Where's" is one word.
    var spokenWords: [String] {
        lowercased().filter { $0 != "'" && $0 != "’" }.split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
