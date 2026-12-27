import Foundation

/// What a question wants from a check of a proof.
public enum ProofRequest: Equatable, Sendable {
    /// Find the first gap.
    case start
    /// Go on behind the last gap.
    case next
    /// The person says that they changed the proof.
    case changed
    /// Look anew, whether because of a change or because of a doubt.
    case again
    /// Why the last gap is one.
    case why
    /// How to close the last gap.
    case fix
    /// Where the last gap is, because its mark is gone.
    case show
}

/// Tells from its words whether a question asks to check a proof. The words are English, like those of `BoardQuestion`.
///
/// Whoever says "check my proof" may go on in any way. With words that can mean many other things, such as "my solution", it is no
/// check when in doubt: Claude still answers then, only with the usual picture.
public enum ProofWords {
    /// Nil for a question that is about something else. "Next gap" and the like only count while a check is open, and `isElsewhere`,
    /// with another app in front than during the check, only if they are clearly about a proof.
    public static func request(in question: String, isOpen: Bool, isElsewhere: Bool = false) -> ProofRequest? {
        let text = plain(question)
        if isOpen, let request = ProofFollowUp.request(in: text, isElsewhere: isElsewhere) { return request }
        return ProofStart.patterns.contains { $0.matches(text) } ? .start : nil
    }

    /// Whether a question that goes on with a check could mean something else on the screen just as well: "continue", "fix it for me". Then
    /// whoever asks must still get what they want.
    public static func mayMeanSomethingElse(_ question: String) -> Bool { ProofFollowUp.isVague(plain(question)) }

    /// Whether it mentions a proof, and not only "my work" or "this solution", which can be anything on the screen.
    public static func namesProof(_ question: String) -> Bool { ProofStart.naming.matches(plain(question)) }

    /// Whether the proof in question is one that Wisp drew: "the proof on the board", or "this proof" with the pointer on a board. Only for
    /// when a board is open. "My proof" is always the person's, because the pointer may just rest on a board.
    public static func meansBoard(_ question: String, isPointingAtOne: Bool) -> Bool {
        let text = plain(question)
        guard !ProofStart.owned.matches(text) else { return false }
        return ProofStart.onBoard.matches(text) || (isPointingAtOne && ProofStart.pointedAt.matches(text))
    }

    /// The words in small letters with one space between them. Commas and ends of sentences are words of their own, "," and ".".
    /// Apostrophes go without a space, so "what's" and "whats" are one word however they were typed or recognized.
    private static func plain(_ question: String) -> String {
        plainer.reduce(question.lowercased()) { $1.pattern.replacing(in: $0, with: $1.replacement) }.trimmingCharacters(in: .whitespaces)
    }

    private static let plainer: [(pattern: WordPattern, replacement: String)] = [
        (WordPattern("['\u{2019}]"), ""),
        (WordPattern("[.,](?=[\\p{L}\\p{N}])"), " "),  // "theorem 2.3" goes on behind its point
        (WordPattern("[.!?:;\u{2026}\\n]+|\\s[-\u{2013}\u{2014}]+\\s|\u{2014}"), " . "),
        (WordPattern(","), " , "),
        (WordPattern("[^\\p{L}\\p{N}.,]+"), " "),
    ]
}

// MARK: - Starting a check

/// Patterns for a question that asks for a check by itself.
enum ProofStart {
    static let naming = WordPattern("\\b(?:\(proofs)|prove[dn]?)\\b")
    static let owned = WordPattern("\\b\(own)\(kind) \(checkable)\\b")
    static let onBoard = WordPattern("\\b(?:the|this|that|your) boards?\\b")
    static let pointedAt = WordPattern("\\b(?:this|that|these|those)\(kind) \(checkable)\\b")
    static let patterns = [
        "(?<!\(notAsked))\\b(?:check|recheck|verify|proofread|review|look over|look through|read over|read through)(?: over| through)? "
            + "(?:\(named)(?! with me\\b)|(?<!read over |read through )\(vague)\(end))",
        "\\blook at \(own)\(kind) \(proofs)(?: please| now)?$",
        "\\b\(proof)(?: [\\w.,]+){0,6}? (?:[.,]|and|(?:can|could|would|will) you)(?: please| just){0,2} (?:check|verify|review) it\\b",
        "(?<!why |how )\\b(?:is|are|was|do|does|\(asking)) (?:\(named)\(detail)\(looks) \(right)|\(vague)\(detail)\(looks) \(right)\(here))\\b",
        "(?<!how |why )\\b(?:does|do|did|\(asking)) (?:\(named)\(detail)\(degree) \(works)|\(vague)\(detail)\(degree) \(works)\(here))\\b",
        "\\bis (?:this|that|it) an? \(right) (?:proof|solution|argument)\\b",
        "\\bis (?:this|that|it) the (?:right|correct) (?:proof|solution|argument)(?: (?:[.,]|to|for|of|here|or)|$)",
        "\\b(?:\(flaw)|wrong|miss(?:ing)?(?: \\w+){0,3}?) (?:in|with|from) (?:\(named)|\(vague)\(end))",
        "\\b(?:is|are) \(proof) missing (?:an?|one|some|any|cases?|steps?|details?)",
        "\\bwhat(?:s| is| are) \(proof) missing\\b",
        "\\b(?:does|do) \(proof)(?: still)? have (?:an?|any|some)(?: \\w+)? \(flaw)\\b",
        "\\b(?:find|spot|point out|wheres|where is) (?:the|a|any|my)(?: first)? "
            + "(?:gaps?(?: here)?|(?:gap|hole)s? in (?:it|this|that|here))(?: [.,]|$)",
        "\\bwhere (?:does|do|did|is) (?:it|this|that|i|we|\(proof))(?: all)? go(?:ing)? wrong"
            + "(?: here| (?:in|with) (?:it|this|that|\(proof)))?(?: [.,]|$)",
        "\\bwhere (?:does|do|did|is) \(proof) (?:break|fall|fail|stop)(?:ing|s)?\\b",
        "\\b(?:did|have) (?:i|we) (?:prove|proved|proven) (?:it|this|that)(?: [\\w,]+){0,4}? (?:correctly|properly|right)\\b",
    ].map(WordPattern.init)

    /// "Proof of address" is a letter from the bank, and a proof that is attached or compiles is a file.
    private static let proofs = "proofs?(?! (?:of (?:concept|purchase|payment|address|insurance|identity|delivery|residence|income)"
        + "|(?:is|are|was|were|has been|got) (?:attached|uploaded|submitted|sent|saved|included)"
        + "|compiles?|renders?|prints?|opens?|uploads?|loads?|assistants?|environments?|files?|folders?|sheets?|cop(?:y|ies)|reading"
        + "|readers?)\\b)"

    private static let own = "(?:my|our|his|her|their)"
    private static let checkable = "(?:proof|argument|solution|derivation|work)s?"
    private static let any = "(?:\(own)|this|that|these|those|the)"
    /// "linear algebra" in "my linear algebra proof", but not "box for" in "the box for work".
    private static let kind = "(?: (?!(?:for|to|in|at|of|on|from|with|and|or|if|is|that|about|after|before|by|next)\\b)\\w+){0,2}"
    /// Whatever follows, this is about a proof.
    private static let named = "\(any)\(kind) \(proofs)\\b"
    /// These can be many other things, such as a function's second argument, so the words around them must fit.
    private static let vague = "(?:\(any)\(kind) solutions?|\(own)\(kind) work|(?:this|that)\(whole) work"
        + "|(?:\(own)\(kind)|\(any)\(whole)) argument(?! to\\b))\\b"
    private static let whole = "(?: (?:whole|entire|written))?"
    private static let proof = "(?:\(named)|\(vague))"
    /// What may follow a vague one, because "check my work email" is about something else.
    private static let end = "(?= (?:[.,]|(?:again|and|as|at|because|before|below|above|by|carefully|from|here|i|in|it|its|now|of|please"
        + "|quick(?:ly)?|real|really|right|so|step|thanks|that|then|there|too|using|which|one more time|once more"
        + "|to|with(?! me)|on (?:(?:my|the|this) (?:screen|page|board|left|right)|page|problem|part|question|exercise)"
        + "|for (?:me|us|any|gaps?|holes?|mistakes?|errors?|problem|part|question|exercise))\\b)|$)"
    /// "of the spectral theorem"
    private static let detail = "(?: (?:of|for|to|that|by|in|on|from|about|using|here|above|below)\\b(?: [\\w,]+){0,12}?)?"
    private static let degree = "(?: (?:actually|really|still|even|now|all|totally|completely|fully|entirely|logically))?"
    /// "In the right place" says nothing about the proof.
    private static let looks = "(?: (?:is|are|looks?|sounds?|seems?))?\(degree)(?<! the| an| a)"
    private static let right = "(?:right|correct|valid|sound|complete|rigorous|airtight|okay|ok|good|wrong|fine)"
    private static let works = "(?:works?|holds?|makes? sense|checks? out)"
    /// Not "right for the deadline" or "works on Windows".
    private static let here = "(?! (?:on|with|for (?:the|an?|my|our|your|this|it))\\b)"
    private static let flaw = "(?:gaps?|holes?|flaws?|mistakes?|errors?|problems?)"
    /// "Tell me if my argument works", but not "I think my argument works" or "submit if it works".
    private static let asking = "(?<!\(notAsked))(?:(?:tell me|check|verify|confirm|see|know|say|sure|wonder|wondering|ask) (?:if|whether)"
        + "|check|check that|you think|you say)"
    /// What the person does without Claude, or not at all.
    private static let notAsked = ["dont ", "do not ", "never ", "how to ", "\\bi ", "how do you ", "how do we ", "tried to ", "trying to "]
        .joined(separator: "|")
}
