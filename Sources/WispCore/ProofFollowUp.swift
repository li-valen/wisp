/// Tells from its words how a short question goes on with a check of a proof that is open.
enum ProofFollowUp {
    /// More words than a follow-up needs. It also keeps the search short.
    private static let mostWords = 20

    /// `text` is a question as `ProofWords` reads it. Nothing else may be in it: "I fixed it, how do I share this file?" is a new
    /// question. Only in front of "check again" there may be anything.
    static func request(in text: String, isElsewhere: Bool) -> ProofRequest? {
        guard isShort(text) else { return nil }
        if onlyKnown.matches(text + " ") {
            return phrases.first { !(isElsewhere && $0.isVague) && $0.pattern.matches(text) }?.request
        }
        return endingInAgain.matches(text + " ") ? .again : nil
    }

    /// Whether it is one that can be about something else on the screen as well, such as "continue" or "fix it for me".
    static func isVague(_ text: String) -> Bool {
        isShort(text) && onlyKnown.matches(text + " ") && phrases.first { $0.pattern.matches(text) }?.isVague == true
    }

    private static func isShort(_ text: String) -> Bool { text.split(separator: " ").filter { $0 != "." && $0 != "," }.count <= mostWords }

    // MARK: - What people say

    /// When a question holds several, the first one here counts: after a change, Claude looks at the next gap anyway. A vague one fits
    /// many things that may be on the screen.
    private static let phrases: [(request: ProofRequest, pattern: WordPattern, isVague: Bool)] = [
        (.changed, whole(changed), false), (.again, whole(again), false), (.again, whole(doubt), true), (.fix, whole(fixTheGap), false),
        (.fix, whole(fix), true), (.next, whole(nextGap), false), (.next, whole(next), true), (.why, whole(whyAGap), false),
        (.why, whole(why), true), (.show, whole(seen), false),
    ]
    private static func whole(_ words: String) -> WordPattern { WordPattern("\\b(?:\(words))\\b") }

    private static let known = "(?:\([changed, again, doubt, fixTheGap, fix, nextGap, next, whyAGap, why, seen, filler].joined(separator: "|"))) "
    private static let onlyKnown = WordPattern("^(?:\(known))+$")
    private static let endingInAgain = WordPattern("(?<!\(notAsked))\\b(?:\(again)) (?:\(known))*$")
    /// "How do I check it" is not asked of Claude.
    private static let notAsked = [
        "i ", "we ", "they ", "he ", "she ", "dont ", "do not ", "didnt ", "never ", "how to ", "way to ", "tried to ",
    ].map { "\\b" + $0 }.joined(separator: "|")

    private static let step = "(?:gap|hole|step|line|case|part|claim|sentence|proof|argument|solution|work|problem)"
    private static let which = "(?: (?:first|second|third|last|next|base|induction|inductive|main|new|whole|entire|missing))?"
    private static let it = "(?:it|this|that|(?:the|this|that|my)\(which) \(step))"
    /// "This proof" is left out, because that may be another one.
    private static let sameOne = "(?:it|this|that|there|(?:the|that)\(which) (?:gap|hole|step|line|case|part|proof)|this (?:gap|step|line))"
    private static let right = "(?:right|better|correct|fixed|closed|okay|ok|fine)"
    private static let mend = "(?:fix|close|repair|fill|fill in|mend|correct)"
    /// "Close it" by itself means a window or a tab, and Wisp can do that. "How do I close it" is about the gap.
    private static let mendIt = "(?:fix|repair|fill|fill in|mend|correct) (?:it|this|that)"

    /// A few free words may say what was changed, but not another question.
    private static let changed = "(?:i |ive |i have |we |weve |we have )?(?:just |now |also |already )?(?:fixed|changed|corrected|repaired"
        + "|closed|edited|rewrote|rewritten|updated|revised|added|replaced|removed|inserted|included|put in|filled in)(?! my mind)"
        + "(?:(?: [.,](?! (?:is|are|was|where|when|which|will|has|have)\\b))? (?!\(newQuestion)\\b)\\w+){1,8}"
    private static let newQuestion = "(?:how|whats|what(?! (?:you|was|i|we)\\b)|wheres|who|whos|why|can|could|would|should|do|does|did"
        + "|tell|show|open|send|please|check|recheck|look|read|try)"

    private static let again = [
        "(?:check|look|look at|read|try)(?: \(it))? (?:again|now|once more|one more time)", "(?:check|recheck) \(sameOne)",
        "(?:take|have) another look(?: at \(it))?", "(?:how|what) about now", "is (?:\(sameOne)|my\(which) proof) \(right) now",
        "did (?:i|it|this|that) (?:fix|close) \(sameOne)",
        "(?:i )?(?:disagree|dont agree)(?: with (?:it|this|that))?",
        "(?:its|thats|that is|it is|that isnt|it isnt) (?:not )?(?:really )?a gap",
    ].joined(separator: "|")
    private static let doubt = "is \(sameOne) (?:really )?\(right)|are you (?:really )?sure(?: about (?:it|this|that))?"
        + "|(?:i )?dont think so|(?:thats|that is|youre) wrong|i think (?:thats|its|\(sameOne) (?:is|does)) (?:\(right)|follow|true|clear)"

    private static let fixTheGap = "(?:how (?:do|can|could|would|should) (?:i|we|you) |how to |help me )?"
        + "\(mend) (?:the|this|that|my)\(which) \(step)"
        + "|what (?:do|should|can|could) (?:i|we) do about (?:the|this|that) \(step)"
    private static let fix = [
        "how (?:do|can|could|would|should) (?:i|we|you) \(mend)(?: (?:it|this|that))?", "how to \(mend)(?: (?:it|this|that))?",
        "help me \(mend)(?: (?:it|this|that))?", mendIt, "(?:a |another |one )?hint",
        "what (?:do|should|can|could) (?:i|we) do about (?:it|this|that)", "(?:whats|what is|show me) the (?:fix|repair)",
        "(?:whole|full|complete|entire) (?:fix|repair)",
    ].joined(separator: "|")

    private static let nextGap = "(?:next|other|more|another|further|second) (?:gap|hole)s?|is the rest of (?:the|my|this) proof \(right)"
        + "|is that the (?:only|last) (?:gap|hole)"
    private static let next = [
        "next(?: \(flaw)| one)?", "(?:other|more|another|further)(?: \(flaw)| one)", "(?:any|some)thing else(?: wrong| missing)?",
        "what else(?: is wrong| is missing)?", "any more", "is the rest(?: of it)? \(right)", "is everything else \(right)",
        "is (?:that|it) (?:all|everything)", "go on(?: to)?", "keep (?:going|checking)", "carry on", "continue",
    ].joined(separator: "|")
    private static let flaw = "(?:mistake|error|problem|issue)s?"

    private static let whyAGap = "why (?:is|isnt|does|doesnt|do|dont|cant|wont|would|wouldnt) \(sameOne)(?: not)? "
        + "(?:a gap|a hole|follow|hold)"
    private static let why = [
        "why (?:is|isnt) \(sameOne)(?: not)? "
            + "(?:an? (?:problem|mistake|error)|wrong|enough|true|clear|allowed|missing|necessary|needed|\(right))",
        "why (?:does|doesnt) \(sameOne)(?: not)? (?:work|matter)", "why(?: not| is that)?", "how (?:so|come)",
        "what do you mean(?: by (?:it|this|that))?", "what does that mean", "i (?:dont|do not) (?:get|understand|see)(?: (?:why|\(it)))?",
        "explain(?: \(sameOne))?", "whats (?:wrong|missing)(?: with (?:it|this|that))?",
    ].joined(separator: "|")

    /// The mark is gone, because the person scrolled or looked something up. "Find the gap" and "where is the first gap" start anew.
    private static let seen = [
        "(?:wheres|where is|where was|show me|show|point at|point to) (?:the|that|this)(?: last| same)? (?:gap|hole)(?: again| once more)?",
        "(?:mark|underline) (?:it|that|this|(?:the|that|this)(?: last| same)? (?:gap|hole))(?: again| once more)?",
    ].joined(separator: "|")

    /// Words around a follow-up that change nothing.
    private static let filler = [
        "[.,]", "okay", "ok", "all right", "alright", "right", "great", "good", "cool", "thanks", "thank you", "yes", "yeah", "no", "so", "and",
        "but", "then", "now", "please", "just", "hey", "wisp", "um", "uh", "hm", "hmm", "well", "got it", "i see", "oh", "wait", "sorry",
        "(?:can|could|would) you", "(?:can|could|may) i have", "i need", "for me", "to me", "me", "the", "a", "done", "where is", "wheres",
        "is there", "are there", "any", "do you see", "whats", "what is", "show", "find", "tell", "give", "lets", "here",
        "in (?:my|the|this|that) (?:proof|solution|argument|work)", "in it", "in there",
    ].joined(separator: "|")
}
