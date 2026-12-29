/// A question about several things at once: a row of icons that was circled, or tips. Claude would answer with half a minute of talk about one mark, or none.
///
/// It only gets this note with such a question. When in doubt it does, because it fits every question that has more than one answer.
public enum ManyThings {
    public static func note(for question: String) -> String? { isAsked(in: question) ? text : nil }

    static let text = """
    This may be about several things. Take one after the other: a small mark on it, its name and half a sentence, then the next one, five at most. If there \
    are more, or if you give three tips or more, end with one board of text that has all of them, a line for each, and one short sentence about it. Only if \
    none of it is on the screen, that board comes first.
    """

    private static let all = ["all of these", "all of those", "all these", "all those", "each of", "every one of", "explain each", "these icons", "these buttons", "these symbols", "these tools", "these settings", "these options",
                              "those icons", "those buttons", "which of these", "what are these", "what are those", "what do these", "what do those"]
    private static let several = ["tips", "ideas", "suggestions", "ways to", "tricks", "mistakes", "what can i improve", "what could i improve", "how can i improve", "how could i improve", "what should i change"]

    static func isAsked(in question: String) -> Bool {
        let words = " " + question.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
        return (all + several).contains { words.contains(" " + $0 + " ") }
    }
}
