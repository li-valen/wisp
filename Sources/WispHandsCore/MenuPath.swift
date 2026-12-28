/// Finds a menu item by the title Claude wrote.
public enum MenuPath {
    /// The first title that is the same, in any case and with or without "…" at its end. Otherwise the one that begins
    /// like this, as "Undo Typing" does for "Undo", but only if there is no second one.
    public static func index(of title: String, in titles: [String]) -> Int? {
        let wanted = plain(title)
        guard !wanted.isEmpty else { return nil }
        let plainTitles = titles.map(plain)
        if let same = plainTitles.firstIndex(of: wanted) { return same }
        let beginnings = plainTitles.indices.filter { plainTitles[$0].hasPrefix(wanted) }
        return beginnings.count == 1 ? beginnings[0] : nil
    }

    /// Whether they are the same, in any case and with or without "…". A beginning does not count: nobody sees what was chosen instead.
    public static func isSame(_ one: String, _ other: String) -> Bool { !plain(one).isEmpty && plain(one) == plain(other) }

    private static func plain(_ title: String) -> String {
        let line = oneLine(title)
        let dots = ["…", "..."].first(where: line.hasSuffix)?.count ?? 0
        return oneLine(line.dropLast(dots)).lowercased()
    }

    private static func oneLine(_ text: some StringProtocol) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
