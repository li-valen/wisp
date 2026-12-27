/// How much of what was shown the person hands over.
public enum HandoverScope: Equatable, Sendable {
    case all
    case nextStep
    /// By its number, from 1.
    case step(Int)
}

/// What came before the words. The less it was about doing something, the more plainly the words have to say what is wanted.
public enum HandoverCue: Int, Comparable, Sendable {
    /// Something was marked, whatever the question was.
    case marked
    /// The question was how to do something.
    case howTo
    /// And Wisp has just offered to do it.
    case offered

    public static func < (one: HandoverCue, other: HandoverCue) -> Bool { one.rawValue < other.rawValue }
}

/// Recognizes "do it for me". It has to be the whole sentence, apart from words such as "okay" and "please": anything more
/// is a question of its own, and Claude gets that as it is.
///
/// Hand it the person's own words, never text from a screen or an answer.
public enum HandoverWords {
    /// What the slip says, and what is asked when it is clicked.
    public static let onTheSlip = "Do it for me"

    private static let plain = sentences("do it", "do it all", "do all of it")
    /// "Can you do that?" can also mean whether that is allowed. These need a how-to before them, or "for me".
    private static let vague = sentences(
        "do that", "do all of that", "do the whole thing", "do everything", "do the rest", "do the steps", "do all the steps",
        "do all of the steps"
    )
    /// Without "for me" it is about something that comes next.
    private static let onlyForMe = sentences("do this")
    /// "Please do" is only "do" without the words that change nothing.
    private static let onlyAfterAnOffer = sentences("go ahead", "do")
    /// "Yes please" says yes to an offer. "Okay, thanks" is a no.
    private static let agreeing: Set<String> = ["yes", "yeah", "yep", "sure", "ok", "okay"]
    private static let nextStep = sentences("do the next step", "do the first step", "do one step")
    /// After an explanation this is the next problem on the sheet, also with "for me".
    private static let nextOne = sentences("do the next one", "do the first one", "do the next")
    private static let numbers = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]

    private static let openings = sentences(
        "can you", "could you", "would you", "will you", "you", "go ahead and", "go on and", "i want you to", "id like you to"
    )
    /// These change nothing, wherever they stand.
    private static let empty: Set<String> = ["please", "just", "only", "um", "uh", "wisp"]
    private static let before: Set<String> = [
        "ok", "okay", "yes", "yeah", "yep", "sure", "no", "hey", "so", "well", "and", "now", "then", "alright", "right", "great", "good",
        "cool", "perfect", "thanks", "thank", "oh", "actually",
    ]
    private static let after: Set<String> = ["now", "then", "thanks", "ok", "okay", "right"]

    /// Nil if the sentence is anything else.
    public static func scope(of sentence: String, after cue: HandoverCue) -> HandoverScope? {
        let said = sentence.spokenWords.filter { !empty.contains($0) }
        if cue >= .offered, !said.isEmpty, said.allSatisfy(agreeing.contains) { return .all }
        let (words, isForMe) = core(of: said)
        if plain.contains(words) || (isForMe && onlyForMe.contains(words)) { return .all }
        if vague.contains(words) { return isForMe || cue >= .howTo ? .all : nil }
        if onlyAfterAnOffer.contains(words) { return cue >= .offered ? .all : nil }
        if nextStep.contains(words) || (cue >= .howTo && nextOne.contains(words)) { return .nextStep }
        return step(words)
    }

    /// "Do step two".
    private static func step(_ words: [String]) -> HandoverScope? {
        guard words.count == 3, words.starts(with: ["do", "step"]) else { return nil }
        let number = numbers.firstIndex(of: words[2]).map { $0 + 1 } ?? Int(words[2])
        return number.flatMap { (1...numbers.count).contains($0) ? .step($0) : nil }
    }

    private static func core(of words: [String]) -> (words: [String], isForMe: Bool) {
        var rest = withoutOpening(words[...])
        while let last = rest.last, after.contains(last) { rest = rest.dropLast() }
        let isForMe = rest.suffix(2) == ["for", "me"]
        return (Array(isForMe ? rest.dropLast(2) : rest), isForMe)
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
