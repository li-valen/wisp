/// Tells whether a menu item pastes. Wisp does not type into password fields, and Paste is another way to do that.
public enum PasteItem {
    /// `letter` is that of its shortcut. Menus that open with the right mouse button mostly show none, so the title counts too.
    public static func isPaste(title: String, letter: String?) -> Bool {
        letter?.lowercased() == "v" || RiskText(title).starts(with: words)
    }

    private static let words = ["paste", "einsetzen", "einfügen", "coller", "pegar", "粘贴", "貼上"].map(RiskText.init)
}
