/// Tells whether a menu item pastes. Wisp does not type into password fields, and Paste is another way to do that. And whether it copies: what
/// the person has copied must not be lost.
public enum PasteItem {
    /// `letter` is that of its shortcut, which is the same in most languages. Menus that open with the right mouse button mostly show none, so the title
    /// counts too.
    public static func isPaste(title: String, letter: String?) -> Bool {
        letter?.lowercased() == "v" || RiskText(title).starts(with: words)
    }

    public static func isCopy(title: String, letter: String?) -> Bool {
        ["c", "x"].contains(letter?.lowercased()) || RiskText(title).starts(with: copying)
    }

    private static let copying = [
        "copy", "cut", "kopieren", "ausschneiden", "copier", "couper", "copiar", "cortar", "拷贝", "剪切", "複製", "剪下",
    ].map(RiskText.init)
    private static let words = ["paste", "einsetzen", "einfügen", "coller", "pegar", "粘贴", "貼上"].map(RiskText.init)
}
