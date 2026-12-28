import WispCore

/// Whether the person's words ask for something to go for good: "delete the old ones", "close it without saving", "start from scratch". It only matters while
/// the question before risky steps is turned off. Such a step is done then if they have asked for it, and otherwise left alone.
public enum LosingWords {
    /// - Parameter last: What was said before. "Yes" and "do it for me" are about that.
    public static func askForIt(_ words: String, after last: Exchange? = nil) -> Bool {
        if speak(words) { return true }
        guard let last, AskedWords.isYes(words) || HandoverWords.scope(of: words, after: .howTo) != nil else { return false }
        return speak(last.user) || speak(last.assistant)
    }

    private static func speak(_ words: String) -> Bool {
        let text = RiskText(words)
        return pattern.matches(AskedWords.plain(words)) || text.hasWord(startingWith: RiskWords.deleting)
            || [RiskWords.delete, RiskWords.eraseForGood, RiskWords.givesUp].contains(where: text.hasAny)
    }

    /// Without accents, as `AskedWords` has them.
    private static let pattern = WordPattern("""
    \\b(?:discard\\w*|throw\\w* (?:\\w+ ){0,3}(?:away|out)|get rid|clear|clean\\w*|empty|trash|wipe\\w*|purge|overwrit\\w*|replac\\w*|reset\\w*|revert\\w*|undo|\
    roll\\w* back|restore|format|uninstall\\w*|drop|abandon|scratch|(?:not|dont|without|no) (?:\\w+ ){0,2}sav(?:e|ing)|verw[ei]rf\\w*|ersetz\\w*|uberschreib\\w*|\
    leere?n?|aufraumen|zurucksetz\\w*|wegwerf\\w*|(?:nicht|ohne) (?:\\w+ ){0,2}(?:speichern|sichern)|remplac\\w*|vide[rz]?|jete[rz]?|nettoie\\w*|\
    sans (?:enregistrer|sauvegarder)|reemplaz\\w*|sobrescrib\\w*|vacia\\w*|descart\\w*|limpia\\w*|sin guardar)\\b|清空|清理|丢弃|丟棄|覆盖|覆蓋|重置
    """)
}
