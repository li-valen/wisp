import WispCore

/// Whether the person's words ask for something on the clipboard. Otherwise a task that copies would take away what they have copied for themselves.
public enum CopyingWords {
    public static func askForIt(_ words: String, after last: Exchange? = nil) -> Bool {
        if pattern.matches(AskedWords.plain(words)) { return true }
        guard let last, AskedWords.isYes(words) || HandoverWords.scope(of: words, after: .howTo) != nil else { return false }
        return pattern.matches(AskedWords.plain(last.user)) || pattern.matches(AskedWords.plain(last.assistant))
    }

    private static let pattern = WordPattern("""
    \\b(?:copy|copies|copying|clipboard|pasteboard|cut|paste|duplicate|kopiere?n?|zwischenablage|ausschneiden|einfugen|copie[rz]?|presse papiers?|coller?|copia[r]?|portapapeles|\
    cortar|pegar)\\b|复制|複製|拷贝|剪贴板|粘贴
    """)
}
