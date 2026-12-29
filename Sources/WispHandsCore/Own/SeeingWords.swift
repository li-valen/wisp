import WispCore

/// Whether the person's words ask to see what has to be opened for them: "open Notes and write a list", "show me the trains". For everything else an app is only
/// a tool. "Put milk on my list" needs Notes and shows it to nobody, and whoever has asked for that thinks about their next sentence meanwhile.
public enum SeeingWords {
    /// - Parameter last: What was said before. "Yes" and "do it for me" are about that.
    public static func asksToSee(_ words: String, after last: Exchange? = nil) -> Bool {
        let parts = AskedWords(words).parts.filter { !$0.isQuestion }
        if parts.indices.contains(where: { (order.matches(parts[$0].core) || order.matches(parts[$0].words)) && !isAnswered(at: $0, of: parts) }) { return true }
        guard let last, AskedWords.isYes(words) || HandoverWords.scope(of: words, after: .howTo) != nil else { return false }
        return [last.user, AskedWords.lastQuestion(in: last.assistant)].contains { anywhere.matches(AskedWords.plain($0)) }
    }

    /// Whether all they want is to know something: "how long does it take to get there", "any good Thai places near me". A task beside it makes an app a tool again.
    public static func asksToKnow(_ words: String) -> Bool {
        let parts = AskedWords(words).parts
        return QuestionPurpose(of: words) == .answer || !parts.isEmpty && parts.allSatisfy { $0.isQuestion || knowing.matches($0.core) }
    }

    public static func showing(for words: String, after last: Exchange? = nil) -> Showing {
        asksToSee(words, after: last) ? .atOnce : asksToKnow(words) ? .ifTheyRest : .atTheEnd
    }

    private static let knowing = WordPattern("""
    ^(?:any|anyone|anybody|anything|am i|hows|wheres|whens|whos|theres|check|look (?:it |that |this )?up|look for|find|google|search|tell me|let me know|i wonder|\
    wann|welche\\w*|wer|sag mir|quand|quel\\w*|combien|dime|cuando|cuanto|quien)\\b
    """)

    /// "Show me where the share button is, and put milk on my list." The first half is about what they look at already, and only the other one needs an app. It
    /// counts all the same if one of the two speaks of the other: "show me which one is the cheapest, and book it", "... and show me how it looks".
    private static func isAnswered(at index: Int, of parts: [AskedWords.Part]) -> Bool {
        let part = parts[index].core, isTask = { (part: AskedWords.Part) in !statement.matches(part.core) }
        if parts[(index + 1)...].contains(where: { isTask($0) && !refersBack.matches($0.core) }), explains.matches(part) || pointsOut.matches(part) { return true }
        return parts[..<index].contains(where: isTask) && !refersBack.matches(part) && pointsOut.matches(part)
    }

    private static let showMe = "^(?:show (?:me|us)|let me see|zeige? (?:mir|uns)|montre moi|muestrame|ensename)"
    private static let explains = WordPattern("\(showMe) (?:what|which|why|when|who|whose|if|whether|was|welche\\w*|warum|quel\\w*|pourquoi|que|cual\\w*)\\b")
    private static let pointsOut = WordPattern(
        "\(showMe) (?:(?:where|how|wo|wie|ou|comment|donde|como)\\b|.*\\b(?:button|icon|menu|link|field|tab|switch|checkbox|shortcut)s?$)"
    )
    private static let refersBack = WordPattern("\\b(?:it|its|them|those|these|there|ones?|es|dort|alli)\\b|\\b(?:that|this|das|eso|esto)$")
    private static let statement = WordPattern(
        "^(?:i|im|ive|id|its?|my|the|this|that|these|those|theres?|because|since|but|we|he|she|they|you|your|if|when|while|or|not|no|yes|thanks?|thank you)\\b"
    )

    /// Without accents, as `AskedWords` has them.
    private static let verbs = """
    open|launch|show|display|bring (?:it |that |this |them )?(?:up|back)|bring me|pull (?:it |that |this |them )?up|take me|get me to|let me (?:see|have a look|look)|go (?:back )?to|\
    switch(?: over| back)? to|jump to|start(?: up)?(?! (?:a|an|the|with|by|over|on|to|from|again|new)\\b)|offne|zeige?|zeig mir|starte|geh(?:e)? (?:zu|auf)|wechsle|ruf|\
    ouvre|ouvrir|montre|affiche|lance|va sur|abre|abrir|muestra|muestrame|ensename|lanza|ve a|打开|打開|开启|显示|顯示|让我看|給我看|给我看
    """
    private static let order = WordPattern("^(?:\(verbs))(?=\\b|\\p{Han})")
    private static let anywhere = WordPattern("\\b(?:open|show|see|find|look at|get to|go to|launch|switch to|offnen?|zeigen?|ouvr\\w+|montrer?|abr\\w+|mostrar|ver)\\b|打开|打開|显示")
}
