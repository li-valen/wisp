import Foundation

/// What a question wants from a check of a proof.
public enum ProofRequest: Equatable, Sendable {
    /// Find the first gap.
    case start
    /// Go on behind the last gap.
    case next
    /// The proof was changed, so look anew.
    case again
    /// How to close the last gap.
    case fix
}

/// Tells from its words whether a question asks to check a proof. The words are English, like those of `BoardQuestion`.
///
/// When in doubt it is no check. Claude still answers then, only with the usual picture, while the other mistake would make an
/// unrelated question slower and dearer.
public enum ProofWords {
    /// More words than a follow-up needs. It also keeps the search short.
    private static let longestFollowUp = 14

    /// Nil for a question that is about something else. "Next gap" and the like only count while a check is open.
    public static func request(in question: String, isOpen: Bool) -> ProofRequest? {
        let words = words(in: question)
        let text = words.joined(separator: " ")
        if isOpen, words.count <= longestFollowUp, let request = followUp(in: text) { return request }
        return Check.patterns.contains { matches(text, $0) } ? .start : nil
    }

    /// Nothing else may be in it: "I fixed it, how do I share this file?" is a new question.
    private static func followUp(in text: String) -> ProofRequest? {
        let known = FollowUp.phrases.map(\.pattern) + [FollowUp.filler]
        guard matches(text + " ", "^(?:(?:\(known.joined(separator: "|"))) )+$") else { return nil }
        return FollowUp.phrases.first { matches(text, "\\b(?:\($0.pattern))\\b") }?.request
    }

    /// Apostrophes go without a space, so "what's" and "whats" are one word however they were typed or recognized.
    private static func words(in question: String) -> [String] {
        question.lowercased().filter { $0 != "'" && $0 != "\u{2019}" }
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }
}

// MARK: - Starting a check

private enum Check {
    static let patterns = [
        "(?<!\(notAsked))\\b(?:check|recheck|verify|proofread)(?: over| through)? \(proof)\(end)",
        "\\b(?:review|look over) (?=\(own) )\(proof)\(end)",
        "\\b\(proof) and (?:check|verify) it\\b",
        "(?<!why |how )\\b(?:is|are|was|\(asking)) \(proof)\(detail)(?: (?:is|are|looks?|sounds?))?(?: \(degree))? \(right)\\b",
        "(?<!how |why )\\b(?:does|do|did|\(asking)) \(proof)\(detail)(?: \(degree))? (?:works?|holds?|makes? sense|checks? out)\\b",
        "\\bis (?:this|that|it) an? \(right) (?:proof|solution|argument)\\b",
        "\\bis (?:this|that|it) the (?:right|correct) (?:proof|solution|argument)\\b",
        "\\b(?:gaps?|holes?|flaws?|mistakes?|errors?|problems?|wrong) (?:in|with) \(proof)\(end)",
        "\\b(?:find|spot|point out|wheres|where is) (?:the|a|any|my)(?: first)? (?:gap|hole)s?(?: here| in (?:it|this|that|here))?$",
        "\\bwhere (?:does|do|did|is) (?:it|this|that|i|we|\(proof))(?: all)? go(?:ing)? wrong(?: here| (?:in|with) (?:it|this|that|\(proof)))?$",
        "\\b(?:did|have) (?:i|we) (?:prove|proved|proven) (?:it|this|that)(?: \\w+){0,4}? (?:correctly|properly|right)\\b",
    ]

    /// "Check that my argument works", but not "I think my argument works".
    private static let asking = "(?:if|whether|check|check that|you think|you say)"
    private static let own = "(?:my|our|his|her|their)"
    private static let any = "(?:\(own)|this|that|these|those|the)"
    /// "linear algebra" in "my linear algebra proof", but not "box for" in "the box for work".
    private static let kind = "(?: (?!(?:for|to|in|at|of|on|from|with|and|or|if|is|that|about|after|before|by|next)\\b)\\w+){0,2}"
    /// "Proof of address" is a letter from the bank.
    private static let proofs = "(?:solutions?|proofs?(?! of (?:concept|purchase|payment|address|insurance|identity|delivery|residence|income)\\b))"
    /// An argument or work can be many other things, such as a function's second argument, so there the words must be closer.
    private static let proof = "(?:\(any)\(kind) \(proofs)|\(own)\(kind) argument|\(any)(?: whole| entire| written)? (?:argument|work))\\b"
    /// What may follow, because "check my work email" is about something else.
    private static let end = "(?= (?:again|and|as|at|before|below|above|by|carefully|for|from|here|i|in|now|of|on|please|right|so|step|"
        + "thanks|that|then|there|to|too|with|which|one more time|once more)\\b|$)"
    /// "of the spectral theorem"
    private static let detail = "(?: (?:of|for|to|that|by|in|on|here|above|below)\\b(?: \\w+){0,8}?)?"
    private static let degree = "(?:actually|really|still|even|now|all|totally|completely|fully|entirely|logically)"
    private static let right = "(?:right|correct|valid|sound|complete|rigorous|okay|ok|wrong|fine)"
    private static let notAsked = ["dont", "do not", "never", "how to", "how do i", "how can i", "how should i", "how do you", "how do we"]
        .map { $0 + " " }.joined(separator: "|")
}

// MARK: - Going on with a check

private enum FollowUp {
    /// When a question holds several, the first one here counts: after a change, Claude looks at the next gap anyway.
    static let phrases: [(request: ProofRequest, pattern: String)] = [(.again, again), (.fix, fix), (.next, next)]

    private static let it = "(?: (?:it|this|that|the (?:gap|hole|step|line|proof)|that (?:gap|hole|step|line)|this (?:gap|step|line)))"
    private static let right = "(?:right|better|correct|fixed|closed|okay|ok|fine)"
    private static let whole = "(?: (?:my|the|this|that)(?: whole| new| entire)? (?:proof|solution|argument|work))"

    private static let again = [
        "(?:check|look|look at|read|try)(?:\(it)|\(whole))? (?:again|now|once more|one more time)", "(?:check|recheck)\(it)",
        "(?:i |ive |i have )?(?:just |now )?(?:fixed|changed|corrected|repaired|closed|edited|rewrote|updated)(?:\(it)|\(whole))",
        "(?:i |ive |i have )?added the missing (?:case|step|part|argument)", "(?:how|what) about now", "is\(it) \(right)(?: now)?",
    ].joined(separator: "|")

    private static let fix = [
        "how (?:do|can|could|would|should) (?:i|we|you) \(mend)\(it)?", "how to \(mend)\(it)?", "help me \(mend)\(it)?", "\(mend)\(it)",
        "(?:a |another |one )?hint", "what (?:do|should|can) (?:i|we) do(?: about it| there| here| instead)?", "(?:whats|what is|show me) the (?:fix|repair)",
    ].joined(separator: "|")
    private static let mend = "(?:fix|close|repair|fill|mend|correct)"

    private static let next = [
        "next(?: \(flaw)| one)?", "(?:other|more|another|further)(?: \(flaw)| one)", "(?:any|some)thing else(?: wrong| missing)?",
        "what else(?: is wrong| is missing)?", "any more", "is the rest(?: of it| of the proof)? \(right)",
        "is that (?:all|everything)", "go on(?: to)?", "keep (?:going|checking)", "carry on", "continue",
    ].joined(separator: "|")
    private static let flaw = "(?:gap|hole|mistake|error|problem|issue)s?"

    /// Words around a follow-up that change nothing.
    static let filler = [
        "okay", "ok", "all right", "alright", "right", "great", "good", "cool", "thanks", "thank you", "yes", "yeah", "no", "so", "and", "then",
        "now", "please", "hey", "wisp", "um", "uh", "well", "got it", "i see", "oh", "can you", "could you", "would you", "for me", "to me",
        "me", "the", "a", "done", "where is", "wheres", "is there", "are there", "any", "do you see", "whats", "what is", "show", "find", "tell",
        "give", "lets", "here", "in (?:my|the|this|that) (?:proof|solution|argument|work)", "in it", "in there",
    ].joined(separator: "|")
}
