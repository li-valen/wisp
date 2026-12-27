/// What a sentence asks to be done with the marks on the screens, if it asks for nothing else.
public enum MarkWish: Equatable, Sendable {
    /// What "clear" is about.
    public enum Scope: Equatable, Sendable {
        /// Whatever was shown last, which can be a board.
        case that
        /// The marks, by their name.
        case marks
        case everything
    }

    case keep
    case clear(Scope)
}

/// Recognizes "keep that there" and "clear that". It has to be the whole sentence, apart from words such as "okay" and "please".
/// The sentences are English. In any other language Claude hears them.
public enum MarkWords {
    /// What the verb is about.
    private enum Thing { case that, mark, vague }

    private static let pointers: Set<String> = ["that", "this", "it", "them", "those", "these"]
    private static let owners: Set<String> = ["the", "that", "this", "those", "these", "your"]
    /// What a mark is called, whatever else on a screen may be called the same.
    private static let marks: Set<String> = [
        "mark", "marks", "drawing", "drawings", "circle", "circles", "ring", "rings", "arrow", "arrows", "highlight", "highlights", "highlighting",
    ]
    /// These can just as well be something in an app, so they are only kept and never cleared.
    private static let vague: Set<String> = [
        "line", "lines", "curve", "tangent", "frame", "frames", "box", "boxes", "number", "numbers", "pin", "pins", "underline",
    ]
    private static let everything: Set<String> = ["everything", "all", "all of it", "it all", "all of that", "the screen", "my screen"]
    private static let places: Set<String> = [
        "there", "here", "up", "on", "up there", "on there", "on screen", "on the screen", "where it is", "where they are",
    ]
    private static let gone: Set<String> = ["away", "off", "down"]

    /// "Leave it" means never mind, so that needs a place. "Delete that" can be the file with the ring around it.
    private static let keeping: Set<String> = ["keep", "pin"], leaving = "leave", taking = "take"
    private static let clearing: Set<String> = ["clear", "wipe"], removing: Set<String> = ["remove", "erase", "delete", "hide"]

    private static let before: Set<String> = [
        "please", "wisp", "hey", "ok", "okay", "um", "uh", "so", "well", "yes", "yeah", "no", "and", "now", "then", "just", "great", "good", "thanks",
        "can", "could", "would", "will", "you",
    ]
    private static let after: Set<String> = ["please", "wisp", "now", "thanks", "thank", "you", "for", "me"]
    private static let longest = 8
    private static let vocabulary = pointers.union(owners).union(marks).union(vague).union(gone).union(after).union(keeping).union(clearing).union(removing)
        .union([leaving, taking]).union(everything.union(places).flatMap { $0.split(separator: " ").map(String.init) })

    public static func wish(in sentence: String) -> MarkWish? {
        let words = sentence.spokenWords.drop(while: before.contains)
        let said = words.prefix(words.reversed().drop(while: after.contains).count)
        guard let refused = withoutRefusal(said) else { return wish(said) }
        guard case .clear = wish(refused, isRefused: true) else { return nil }
        return .keep
    }

    /// Whether a sentence that is still being said is such a wish, or can become one with more words. The last word may be cut off.
    public static func mayBecomeWish(_ soFar: String) -> Bool {
        let words = soFar.spokenWords.drop(while: before.contains)
        guard words.first != "do", words.first != "dont" else { return words.count == 1 || withoutRefusal(words).map(mayBegin) ?? false }
        return mayBegin(words) || (words.count == 1 && "dont".hasPrefix(words.first ?? ""))
    }

    private static func mayBegin(_ words: ArraySlice<String>) -> Bool {
        guard let first = words.first, let last = words.last else { return true }
        guard words.count <= longest, words.dropLast().allSatisfy(vocabulary.contains), vocabulary.contains(where: { $0.hasPrefix(last) }) else { return false }
        return keeping.union(clearing).union(removing).union([leaving, taking]).contains { words.count == 1 ? $0.hasPrefix(first) : $0 == first }
    }

    private static func withoutRefusal(_ words: ArraySlice<String>) -> ArraySlice<String>? {
        if words.first == "dont" { return words.dropFirst() }
        return words.starts(with: ["do", "not"]) ? words.dropFirst(2) : nil
    }

    private static func wish(_ words: ArraySlice<String>, isRefused: Bool = false) -> MarkWish? {
        guard let verb = words.first else { return nil }
        if clearing.contains(verb), everything.contains(words.dropFirst().joined(separator: " ")) { return .clear(.everything) }
        guard let (thing, rest) = thing(in: words.dropFirst()) else { return nil }
        let end = rest.joined(separator: " ")
        if keeping.contains(verb) || verb == leaving {
            return places.contains(end) || (end.isEmpty && verb != leaving) ? .keep : nil
        }
        let isDone = verb == taking ? gone.contains(end) : end.isEmpty && (clearing.contains(verb) || removing.contains(verb))
        guard isDone, thing != .vague else { return nil }
        guard thing == .that else { return .clear(.marks) }
        return removing.contains(verb) && !isRefused ? nil : .clear(.that)
    }

    /// What comes right after the verb, and the words behind it.
    private static func thing(in words: ArraySlice<String>) -> (Thing, ArraySlice<String>)? {
        let named = words.first == "all" ? words.dropFirst() : words
        if let owner = named.first, owners.contains(owner), let noun = named.dropFirst().first {
            if marks.contains(noun) { return (.mark, named.dropFirst(2)) }
            if vague.contains(noun) { return (.vague, named.dropFirst(2)) }
        }
        guard let first = words.first, pointers.contains(first) else { return nil }
        return (.that, words.dropFirst())
    }
}
