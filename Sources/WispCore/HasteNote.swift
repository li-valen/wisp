/// Asks Claude to begin at once, for a wish that needs no thought: "switch to dark mode", "put milk on my list". In 29 pairs of answers the first step came half a second
/// sooner, and it was as good. What somebody wants explained, shown or found gets the time it takes: there Claude has to find the right place in a picture.
public enum HasteNote {
    /// - Parameter model: The words are Anthropic's own for Sonnet 5.6, which cannot leave thinking out. Nobody has tried them with another one.
    public static func text(for question: String, model: ClaudeModel) -> String? {
        guard model == .sonnet, isPlainDeed(question) else { return nil }
        return "<app_note>\(words)</app_note>"
    }

    static func isPlainDeed(_ question: String) -> Bool {
        QuestionPurpose(of: question) == .deed && question.count <= longest && !needsThought.matches(question.spokenWords.joined(separator: " "))
    }

    /// From platform.claude.com, "Prompting Claude Sonnet 5.6", section "Reduce thinking".
    private static let words = """
    Use absolutely minimal thinking, however long or hard the request is. Go on instinct and reply immediately. Even one line of thinking is a noticeable delay. \
    The one exception is arithmetic that takes several steps: always work that out in your thinking, using only numbers. Your reply should still be complete. \
    If you're missing information, look it up before you reply.
    """

    /// Enough for a form with all of its details. Whoever says more than that has thought about it, too.
    private static let longest = 600

    private static let needsThought = WordPattern("""
    \\b(?:tell|show|explain|whats?|which|where|wheres|why|how|when|who|look|find|check|see|search|google|compare|translate|summari[sz]e|summary|read|\
    fix|solve|prove|proof|sort|plan|calculate|compute|work out|figure out|total|essay|letter|poem|code|function|script|formula|equation|latex)\\b
    """)
}
