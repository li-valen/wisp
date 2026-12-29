import Foundation

/// Whether an answer begins by saying what Claude lacks, instead of getting it: "I don't have your starting point", "which airport do you mean?", "you could check
/// the weather app". Only counts for one that does nothing on the Mac. English only: in other languages nothing is an excuse.
///
/// It goes by what such sentences mean, in six groups, and not by whole ones. Real answers of 0.8.0 are in the tests.
public struct ExcuseWords: Sendable {
    /// Somebody who wants something done may be asked which one.
    private let mayBeAsked: Bool
    /// "How do I ...?" is answered with where to look.
    private let isHowTo: Bool

    public init(question: String) {
        let words = question.spokenWords.joined(separator: " ")
        mayBeAsked = Self.wantsQuestions.matches(words) || !Self.books.matches(words) && (QuestionPurpose(of: question) == .deed || Self.reachesSomebody.matches(words))
        isHowTo = Self.howTo.matches(words)
    }

    /// Nil as long as nobody can say. It is known with the first sentence, or the part of it that is heard first, so that nobody waits for it.
    /// - Parameter isWhole: Whether all of the answer is here.
    public func isExcuse(_ answer: String, isWhole: Bool) -> Bool? {
        if Self.isAnswer(answer) { return false }
        guard let first = Self.firstSentence(of: answer, isWhole: isWhole) else { return isWhole ? false : nil }
        let words = first.spokenWords.joined(separator: " ")
        guard Self.opensQuestion.matches(words), let mark = first.last else { return isOne(first) }
        // The voice begins at a comma, and whether it is a question is only known at the end.
        let all = Self.spoken(in: answer), start = all.range(of: first)?.lowerBound ?? all.startIndex
        let last = ",;:".contains(mark) ? all[start...].firstIndex { "?.!".contains($0) } : all.range(of: first).map { all.index(before: $0.upperBound) }
        guard let last else { return isWhole ? false : nil }
        let sentence = String(all[start...last])
        if isOne(sentence) { return true }
        // "Which restaurant, what day, and for how many people?" is one too, unless Claude answers it itself.
        guard !mayBeAsked, sentence.hasSuffix("?"), Self.asksFor.matches(words) else { return false }
        return all[all.index(after: last)...].contains(where: \.isLetter) ? false : isWhole ? true : nil
    }

    private func isOne(_ sentence: String) -> Bool {
        let words = sentence.spokenWords.joined(separator: " ")
        guard !Self.secrets.matches(words) else { return false }
        if Self.lacks.matches(words) || Self.hidden.matches(words) || Self.outdated.matches(words) { return true }
        if !isHowTo, Self.sendsThem.matches(words) { return true }
        return !mayBeAsked && sentence.contains("?") && Self.asksThem.matches(words)
    }

    /// Whether an answer that begins like one warns them, or says that something was left undone on purpose: "I can't confirm it, so don't pay yet".
    public static func isWarning(_ answer: String) -> Bool { warning.matches(answer.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")) }

    private static let warning = WordPattern("""
    \\b(?:scams?|scammers?|fraud|phishing|trap|fake|suspicious|warning sign|red flag|be careful|(?:don't|do not|never) (?:\\w+ ){0,2}(?:click|pay|send|open|share|reply|answer|press|use|drink|take|sign|install|call)|\
    not saved|isn't saved|is saved|unsaved|be lost|would (?:book|answer|send|close|delete|lose|buy|order|cancel)|haven't (?:clicked|sent|paid|booked|deleted|changed|pressed|ordered|signed))\\b
    """)

    // MARK: - The first sentence

    /// Whether that is clear with the first line already: whoever draws a board has something to say. And a mark waits for the first word only, because most
    /// answers that begin with one are none.
    private static func isAnswer(_ answer: String) -> Bool {
        let lines = answer.split(separator: "\n").map { $0.drop(while: \.isWhitespace) }.filter { !$0.isEmpty }
        guard let first = lines.first(where: { !$0.hasPrefix("@") }) else { return lines.contains { $0.hasPrefix("@board") } }
        // The last word may go on.
        guard lines.first?.hasPrefix("@") == true, let end = first.firstIndex(where: \.isWhitespace), let word = String(first[..<end]).spokenWords.first else { return false }
        return !beginnings.contains(word)
    }

    /// How an excuse can begin, or what goes before one.
    private static let beginnings: Set<String> = [
        "i", "im", "id", "which", "what", "where", "who", "whose", "when", "how", "do", "did", "are", "would", "should", "shall", "is", "can", "could", "you", "your", "youd", "youll", "this",
        "the", "that", "theres", "there", "it", "its", "nothing", "as", "from", "my", "to", "try", "check", "tell", "let", "and", "so", "well", "sorry", "sure", "ok", "okay", "yes", "no", "hm",
        "hmm", "of", "without", "unfortunately", "open",
    ]

    /// "Sure." says nothing yet.
    private static func firstSentence(of answer: String, isWhole: Bool) -> String? {
        let (chunker, sentences) = SpeechChunker().appending(spoken(in: answer))
        return (sentences + (isWhole ? chunker.finish() : [])).first { !filler.matches($0.spokenWords.joined(separator: " ")) }
    }

    /// Without the lines that draw.
    private static func spoken(in answer: String) -> String {
        answer.split(separator: "\n", omittingEmptySubsequences: false).filter { $0.first { !$0.isWhitespace } != "@" }.joined(separator: "\n")
    }

    // MARK: - The words

    private static let filler = WordPattern("^(?:sure|sorry|okay|ok|happy to|of course|hm+|well|good question|yes|no|gladly)$")
    private static let howTo = WordPattern("^(?:how|where) (?:do|can|could|would|should|to)\\b")
    /// The wrong one would get it.
    private static let reachesSomebody = WordPattern(
        "^(?:(?:please|can you|could you|will you|would you) )*(?:(?:tell|ask|let) (?!me\\b|us\\b)|(?:text|message|mail|email|call|invite|order|cancel|move)\\b)"
    )
    /// To look for a free table or room does no harm, and nothing is booked without a yes.
    private static let books = WordPattern("^(?:(?:please|can you|could you|will you|would you) )*(?:book|reserve|find|get) (?:me |us )?(?:a|an|the|some)\\b")
    private static let wantsQuestions = WordPattern("\\b(?:quiz|test|ask|interview) (?:me|us)\\b|\\bquestions?\\b")
    private static let secrets = WordPattern("\\b(?:passwords?|passcodes?|pin|security codes?|card numbers?)\\b")

    private static let cannot = "(?:cant|cannot|can not|couldnt|could not|(?:a?m|was) not able to|wasnt able to|a?m unable to|have no way (?:to|of))"
    /// "I can't see", "I don't have", "I'd need to know".
    private static let lacks = WordPattern("""
    \\bi ?\(cannot)(?: [a-z]+ly)? (?:see|tell|check|look|find|access|know|knowing|say|confirm|get|give|pull|verify|browse|search|reach)\\b|\
    \\bi (?:really |still |currently )?(?:dont|do not) (?:see|have|know|find)\\b|\\bi (?:see|have|find) (?:no|nothing)\\b|\\bi only see\\b|\
    \\bi(?:d| would)? need (?:to know|your|more)\\b|\\bim not sure (?:where|which|what|who)\\b
    """)
    /// "Nothing on your screen shows", "this page doesn't say".
    private static let hidden = WordPattern("""
    \\bnothing (?:about [a-z]+(?: [a-z]+)? )?(?:is )?(?:on|in) (?:your|this|the|screen)\\b|\\b(?:isnt|arent|not) (?:showing|shown|visible|on (?:your|this|the) (?:screen|page))\\b|\
    ^(?:this|the|your) (?:[a-z]+ ){1,4}(?:doesnt|does not|dont) (?:show|say|give|mention|list|include)\\b|\
    ^theres (?:no|nothing) .*\\b(?:(?:on|in) (?:this|your|the)|here)\\b
    """)
    /// What was true once.
    private static let outdated = WordPattern("""
    \\bas far as i know\\b|\\bthe (?:latest|newest|last)(?: [a-z]+){0,3} i (?:know|knew|heard)\\b|\\bas of my\\b|\\bmy (?:knowledge|information|training)\\b|\\bfrom memory\\b|\
    \\b(?:could|may|might) have changed\\b
    """)
    /// "You could check", "tell me your", "that depends on where you are".
    private static let sendsThem = WordPattern("""
    ^you (?:can|could|might|may|would have to|d have to|ll have to|need to) (?:check|look|search|ask|try|find out)\\b|^try (?:searching|checking|looking)\\b|\
    ^(?:tell me|let me know) (?:your|where|which|what|the|its)\\b|\\bdepends? (?:a lot )?on (?:where|which|what|your|the (?:location|starting|town|city|place|distance))\\b|\
    ^(?:open|go to) (?:maps|mail|calendar|messages|safari|settings|system settings|your|the [a-z]+ app)\\b
    """)

    private static let opensQuestion = WordPattern("^(?:and )?(?:which|what|where|who|whose|when|how|do|did|are|would|should|shall|is|can|could)\\b")
    private static let asksFor = WordPattern("^(?:and )?(?:for )?(?:which|what|where|who|whose|when|how (?:many|much|long|far|late))\\b")
    /// "Which one do you mean?", "should I look it up?"
    private static let asksThem = WordPattern("""
    ^(?:and )?(?:which|what|where|who|whose|when|how|do|did|are|would|should|shall|is|can|could)\\b.*\\b(?:you|your|youre|i)\\b
    """)
}
