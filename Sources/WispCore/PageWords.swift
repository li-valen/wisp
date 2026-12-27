/// Whether a question is about a whole web page, so that the page goes along with it and no turn is lost. English only, like everything that
/// Wisp recognizes by itself: in other languages Claude asks for the page.
///
/// Hand it the person's own words, never text from a page or an answer.
public enum PageWords {
    /// When in doubt no: the page costs a moment and thousands of words, and Claude can still ask for it. "That" and "it" are mostly what Wisp
    /// has just said.
    public static func wantsPage(_ question: String) -> Bool {
        let words = core(of: question)
        return aboutPage.contains { $0.matches(words) }
    }

    /// Whether nothing is to be done, only said. When in doubt no, because then something that was wanted would not happen.
    public static func onlyAsks(_ question: String) -> Bool {
        let words = core(of: question)
        return !anotherSentence.matches(question) && asking.matches(words) && !doing.matches(words)
    }

    // MARK: - The words

    /// "this long article", "the whole page". What else "the paper" or "the discussion" may be, nobody knows.
    private static let page = """
    (?:(?:this|that) (?:[a-z]+ )?(?:page|web ?page|web ?site|site|article|post|thread|story|essay|blog|documentation|docs|tutorial|recipe|paper|discussion)|\
    the (?:[a-z]+ )?(?:page|web ?page|web ?site|article|thread|post|documentation|docs))
    """
    private static let summary = "(?:summary|overview|gist|outline|rundown|recap|tldr|(?:main |key |important )?(?:points?|takeaways?|ideas?|arguments?)|conclusions?|message)"
    /// What may come after it. "Summarize this paper I'm writing" is about something else.
    private static let end = "(?:$| (?:and|in|into|to|for|as|like|with|then|using)\\b)"

    private static let aboutPage = [
        "^(?:quickly |briefly )?(?:summari[sz]e|sum up|recap|outline|skim|read(?: through)?|tl ?dr) \(page)\(end)",
        "^(?:quickly |briefly )?explain this (?:[a-z]+ )?(?:page|web ?page|web ?site|article|post|thread|story|essay|blog|documentation|tutorial)\(end)",
        "^(?:quickly |briefly )?(?:summari[sz]e|sum up|recap|tl ?dr) this$|^sum this up$",
        "^give me (?:a|an|the) (?:[a-z]+ ){0,2}\(summary) (?:of|for|from|in) \(page)\\b",
        "^(?:whats|what is|what are) (?:the )?(?:[a-z]+ ){0,2}\(summary) (?:of|for|from|in) \(page)$",
        "^(?:whats|what is) \(page) (?:all )?about$",
        "^(?:what|where|how) (?:does|do|did) (?:[a-z]+ ){0,3}\(page) (?:say|mention|claim|argue|conclude|explain|cover)\\b",
        "^(?:does|do|did) \(page) (?:say|mention|claim|argue|explain|cover|have) ",
        "^(?:is|are) there (?:anything|something|any|an?) .*\\b(?:on|in) \(page)$",
        // A site has a search of its own.
        "^(?:find|look for) .+ (?:on|in) (?:this|the) (?:page|web ?page|article|post|thread)$",
        "^(?:list|give me|what are) (?:all )?(?:of )?(?:the )?(?:[a-z]+ )?(?:links|headings|sections|tables) (?:on|in|of) \(page)$",
        // "Open Notes and write down what this page says."
        "\\b(?:write|make|create|put|note|jot|type|add|save)\\b.*\\b(?:\(summary) (?:of|from) |what )\(page)\\b",
    ].map(WordPattern.init)

    /// How a sentence begins that wants to know something.
    private static let asking = WordPattern("""
    ^(?:what|whats|whatre|where|wheres|when|whens|why|whys|who|whos|whose|which|how|hows|is|are|was|were|does|do|did|has|have|tell me|summari[sz]e|sum up|\
    recap|tl ?dr|explain|describe|read|skim|find|look for|search for|list|compare|give me (?:a|an|the))\\b
    """)
    /// Words for things that Wisp could do on the Mac, and for what comes after the answer.
    private static let doing = WordPattern("""
    \\b(?:and|then|afterwards?|you|lets|do it|do this|do that|open|close|click|tap|press|type|write|send|mail|email|message|text (?:him|her|them)|reply|answer|post|\
    share|copy|paste|put|save|store|add|insert|remove|delete|make|create|draw|book|buy|order|pay|purchase|subscribe|download|upload|install|print|export|\
    fill|submit|sign|log|join|move|drag|scroll|turn|switch|set|change|rename|schedule|remind|play|pause|start|stop|call|use|enter|select|choose|go|\
    in(?:to)? (?:an?|my|notes|word|pages|mail|slack))\\b
    """)
    /// More comes after the end of a sentence.
    private static let anotherSentence = WordPattern("[.?!;:,\\n]\\s*\\w+\\s+\\w")

    private static let openings = WordPattern("""
    ^(?:(?:hey|hi|ok|okay|so|well|um|uh|wisp|please|just|now|can you|could you|would you|will you|i want you to|id like you to|quickly|tell me) )+(?=\\w)
    """)
    private static let endings = WordPattern("(?: (?:please|thanks|now|for me|quickly))+$")

    /// "Hey Wisp, could you please summarize this for me?" is "summarize this".
    static func core(of question: String) -> String {
        let words = question.spokenWords.joined(separator: " ")
        return endings.replacing(in: openings.replacing(in: words, with: ""), with: "")
    }
}
