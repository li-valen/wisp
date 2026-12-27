/// A sentence that is still being said: whether it is one for the shelf, or can become one with more words. Only asks, and opens nothing.
extension ShelfPhrase {
    private static let bringing: Set<String> = ["bring", "get", "reopen", "re"]
    private static let opening: Set<String> = ["open", "show"]
    /// These stand around the name of a board, wherever that is. Kinds are in here because "the timeline" can be all of a name.
    private static let around = openers.union(closers).union(articles).union(nouns).union(kinds.keys).union([
        "back", "again", "me", "all", "about", "of", "on", "with", "for", "and", "last", "latest", "previous", "one", "it",
    ])

    /// When in doubt it can: Claude is then asked a moment later. What names a board has to be on one of the `entries`, because without a
    /// board that fits the sentence is for Claude after all.
    public static func mayBecome(_ soFar: String, in entries: [ShelfEntry]) -> Bool {
        let words = Array(ShelfIndex.words(in: soFar).drop { openers.contains($0) })
        guard let first = words.first else { return true }
        if mayBecomeForAll(words) { return true }
        guard bringing.contains(first) || opening.contains(first) else { return false }
        let rest = words.dropFirst(words.starts(with: ["re", "open"]) ? 2 : 1)
        // "Show me where Save is" could only be a name with "again" at its end, and no board is called that.
        let name = rest.filter { !around.contains($0) }
        if bringing.contains(first), TextKind(name.joined(separator: " ")) != nil, entries.contains(where: { $0.kind == "text" }) { return true }
        return entries.contains { $0.index.mayBeNamed(name, isTitleOnly: opening.contains(first)) }
    }

    /// The set phrases for all boards, as far as they were said. Words such as "my" can stand anywhere in them.
    private static func mayBecomeForAll(_ words: [String]) -> Bool {
        let words = trimmed(words).filter { $0 != "me" }
        let names = words.filter { !articles.contains($0) }.joined(separator: " ")
        let mine = words.joined(separator: " ")
        return allBoards.contains { $0.hasPrefix(names) } || myBoards.contains { $0.hasPrefix(mine) }
    }
}
