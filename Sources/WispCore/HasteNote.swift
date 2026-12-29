/// Asks Claude to begin at once, for a wish that needs no thought: "switch to dark mode", "put milk on my list". In 29 pairs of answers the first step came half a second
/// sooner, and it was as good. So it did in 75 pairs of questions that are answered with a look elsewhere ("is it going to rain?", 0.35 s) or on the screen ("anything
/// urgent in here?", 0.4 s), and the marks were as good. What is explained on a board gets the time it takes: with this, less of it was told, and one drawing of four was poorer.
public enum HasteNote {
    /// - Parameter model: The words are Anthropic's own for Sonnet 5.6, which cannot leave thinking out. Nobody has tried them with another one.
    public static func text(for question: String, model: ClaudeModel) -> String? {
        guard model == .sonnet, isPlainDeed(question) || isPlainLook(question) else { return nil }
        return "<app_note>\(words)</app_note>"
    }

    /// About what is theirs, near, now or in front of them, and not about how or why something is so.
    static func isPlainLook(_ question: String) -> Bool {
        let words = question.spokenWords.joined(separator: " ")
        guard question.count <= longestQuestion, !explained.matches(words) else { return false }
        return ReadyWay(for: question) != nil || looks.matches(words)
    }

    static func isPlainDeed(_ question: String) -> Bool {
        let words = question.spokenWords.joined(separator: " "), purpose = QuestionPurpose(of: question)
        return (purpose == .deed || purpose == .unclear && order.matches(words)) && question.count <= longest && !needsThought.matches(words)
    }

    /// Orders that `QuestionPurpose` leaves open, because the same words can stand on the screen. Here a mistake only costs Claude a thought.
    private static let order = WordPattern("""
    ^(?:please |can you |could you |hey wisp |wisp |okay |ok )*(?:tell|ask|text|message|email|mail|call|quit|archive|mark|turn|set|start|stop|pause|play|mute|take|move|rename|answer|clear|\
    restart|commit|switch|change|log|sign|use|add|put) (?!me\\b|us\\b|on the\\b|is\\b|of\\b)[a-z0-9]
    """)

    /// From platform.claude.com, "Prompting Claude Sonnet 5.6", section "Reduce thinking". Reflexes get it as well.
    public static let minimalThinking = """
    Use absolutely minimal thinking, however long or hard the request is. Go on instinct and reply immediately. Even one line of thinking is a noticeable delay. \
    The one exception is arithmetic that takes several steps: always work that out in your thinking, using only numbers. Your reply should still be complete.
    """

    private static let words = minimalThinking + " If you're missing information, look it up before you reply."

    /// A long question has something to think about in it.
    private static let longestQuestion = 90

    private static let looks = WordPattern("""
    \\b(?:my|today|tonight|tomorrow|yesterday|now|right now|(?:this|next|last) (?:week|weekend|month|morning|afternoon|evening|night)|near|nearby|around|here|this|these|on (?:monday|tuesday|\
    wednesday|thursday|friday|saturday|sunday)|weather|rain|snow|traffic|open|opens|opening|close|closes|closed|arrived|score|won|win|price|prices|cost|costs|cheap|cheaper|cheapest|latest|newest|\
    flights?|trains?|bus|taxi|tickets?|hotels?|restaurants?|package|meeting|appointment|mail|messages?|calendar|(?:write|wrote|written) (?:back|me)|write back|answer me)\\b|\
    ^(?:where is|wheres|when is|whens|when does|when do|is there|are there|any|anything|did|do i|am i|am i free|have i|which (?:one|wifi|way|printer)|who can|what did|what should i (?:write|answer|take|get))\\b
    """)
    /// Goes on a board, or needs a proof, a reason or a sum. Or Claude has to work out first what it is to do.
    private static let explained = WordPattern("""
    \\b(?:explain|why|show me (?:how|why|where)|how (?:does|do|did|is|are|can|would|should) (?!i get\\b|it look)|prove|proof|solve|derive|calculate|compute|draw|plot|sketch|animate|mean|means|definition|theorem|lemma|\
    latex|exercise|homework|solution|hint|difference|compare|versus|pros and cons|matrix|equation|formula|function|triangle|angle|derivative|integral|percent|summari[sz]e|summary|translate|write a|write an|essay|plan|what is an?|whats an?|tell me (?:more |something )?about)\\b|\
    ^(?:please |can you |could you |wisp )*do (?:it|this|that|them|so|the|all|both)\\b
    """)

    /// Enough for a form with all of its details. Whoever says more than that has thought about it, too.
    private static let longest = 600

    /// "Do it for me" as well: Claude has to work out what that is.
    private static let needsThought = WordPattern("""
    \\b(?:do (?:it|this|that|them|so|the|all|both|step)|(?:tell|let) (?:me|us)|show|explain|whats?|which|where|wheres|why|how|when|who|look|find|check|see|search|google|compare|translate|summari[sz]e|summary|read|\
    fix|solve|prove|proof|sort|plan|calculate|compute|work out|figure out|total|essay|letter|poem|code|function|script|formula|equation|latex)\\b
    """)
}
