import WispCore

/// Whether the person's words ask to see what has to be opened for them: "open Notes and write a list", "show me the trains". For everything else an app is only
/// a tool. "Put milk on my list" needs Notes and shows it to nobody, and whoever has asked for that thinks about their next sentence meanwhile.
public enum SeeingWords {
    /// - Parameter last: What was said before. "Yes" and "do it for me" are about that.
    public static func asksToSee(_ words: String, after last: Exchange? = nil) -> Bool {
        if AskedWords(words).parts.contains(where: { !$0.isQuestion && (order.matches($0.core) || order.matches($0.words)) }) { return true }
        guard let last, AskedWords.isYes(words) || HandoverWords.scope(of: words, after: .howTo) != nil else { return false }
        return [last.user, AskedWords.lastQuestion(in: last.assistant)].contains { anywhere.matches(AskedWords.plain($0)) }
    }

    /// Without accents, as `AskedWords` has them.
    private static let verbs = """
    open|launch|show|display|bring (?:it |that |this |them )?(?:up|back)|bring me|pull (?:it |that |this |them )?up|take me|get me to|let me (?:see|have a look|look)|go (?:back )?to|to|\
    switch(?: over| back)? to|jump to|start(?: up)?(?! (?:a|an|the|with|by|over|on|to|from|again|new)\\b)|offne|zeige?|zeig mir|starte|geh(?:e)? (?:zu|auf)|wechsle|ruf|\
    ouvre|ouvrir|montre|affiche|lance|va sur|abre|abrir|muestra|muestrame|ensename|lanza|ve a|打开|打開|开启|显示|顯示|让我看|給我看|给我看
    """
    private static let order = WordPattern("^(?:\(verbs))(?=\\b|\\p{Han})")
    private static let anywhere = WordPattern("\\b(?:open|show|see|find|look at|get to|go to|launch|switch to|offnen?|zeigen?|ouvr\\w+|montrer?|abr\\w+|mostrar|ver)\\b|打开|打開|显示")
}
