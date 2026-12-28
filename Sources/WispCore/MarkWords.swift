/// What a sentence asks to be done with the marks on the screens, if it asks for nothing else.
public enum MarkWish: Equatable, Sendable {
    /// What "clear" is about.
    public enum Scope: Equatable, Sendable {
        /// Whatever was shown last, which can be a board.
        case that
        /// A mark, and the newest one if nobody says which. One that is called by its name is found by `MarkWords.erased`.
        case mark
        /// All marks.
        case marks
        case everything
    }

    case keep
    case clear(Scope)
}

/// Recognizes "keep that there" and "clear that". It has to be the whole sentence, apart from words such as "okay" and "please".
/// The sentences are English. In any other language Claude hears them.
///
/// It takes only what cannot well be an answer to Claude: "keep it" can mean the sentence that Claude wanted to cut, and "leave it on" the
/// switch with the ring around it.
public enum MarkWords {
    /// What the verb is about.
    private enum Thing: Equatable { case it, that, all, mark, marks, vague }
    typealias Words = ArraySlice<String>

    private static let pointers: Set<String> = ["that", "this", "it", "them", "those", "these"]
    static let owners: Set<String> = ["the", "that", "this", "those", "these", "your"]
    private static let several = phrases("both of them", "both of those", "both of these", "both")
    private static let all = phrases("all of them", "all of those", "all of these", "them all", "those all", "all those", "all these")
    /// What a mark is called, whatever else on a screen may be called the same.
    static let one: Set<String> = ["mark", "drawing", "circle", "ring", "arrow", "highlight"]
    private static let many: Set<String> = ["marks", "drawings", "circles", "rings", "arrows", "highlights", "highlighting"]
    /// These need no "the".
    private static let bare: Set<String> = ["marks", "drawings"]
    /// These can just as well be something in an app, so they are only kept and never cleared.
    private static let vague: Set<String> = [
        "line", "lines", "curve", "tangent", "frame", "frames", "box", "boxes", "number", "numbers", "pin", "pins", "underline",
    ]
    private static let everything = phrases("everything", "all", "all of it", "it all", "all of that", "the screen", "my screen")
    private static let places = phrases(
        "there", "here", "up there", "on there", "on screen", "on the screen", "on my screen", "there on the screen", "there on my screen", "where it is",
        "where they are"
    )
    /// Switches are on, too, and "keep it up" is praise.
    private static let vaguePlaces = phrases("on", "up")
    private static let times = phrases(
        "for a bit", "for a while", "for a moment", "for a minute", "for a second", "for the moment", "for later", "a bit longer", "a little longer", "until im done", "until i am done",
        "until im finished", "till im done", "while i do that", "while i do this", "while i do it"
    )
    static let gone = phrases("away", "off", "down", "off the screen", "off my screen", "off there", "away from there")

    private static let keeping: Set<String> = ["keep", "pin"], letting: Set<String> = ["let", "make"], leaving = "leave", taking = "take"
    private static let clearing: Set<String> = ["clear", "wipe"], removing: Set<String> = ["remove", "erase", "delete", "hide"]
    private static let riddance = ["get", "rid", "of"]

    private static let before: Set<String> = [
        "please", "wisp", "hey", "ok", "okay", "um", "uh", "so", "well", "yes", "yeah", "no", "and", "now", "then", "just", "great", "good", "thanks",
        "can", "could", "would", "will", "you",
    ]
    private static let after: Set<String> = ["please", "wisp", "now", "thanks", "thank", "you", "for", "me"]
    private static let longest = 12
    private static let verbs = keeping.union(letting).union(clearing).union(removing).union([leaving, taking, "get"])
    private static let vocabulary = verbs.union(pointers).union(owners).union(one).union(many).union(vague).union(after).union(["one", "stay", "rid", "of"])
        .union((several + all + everything + places + vaguePlaces + times + gone).joined())

    // MARK: - Whole sentences

    public static func wish(in sentence: String) -> MarkWish? {
        let said = core(of: sentence)
        guard let refused = withoutRefusal(said) else {
            // "No" answers something that Claude said, and what comes then has to name the marks or their place.
            let isAnswer = sentence.spokenWords.prefix(while: before.contains).contains("no")
            return wish(said, isAnswer: isAnswer)
        }
        // "Don't delete that" can be about the file with the ring around it.
        guard case .clear = wish(refused) else { return nil }
        return .keep
    }

    private static func wish(_ words: Words, isAnswer: Bool = false) -> MarkWish? {
        guard let (verb, rest) = verb(of: words) else { return nil }
        if clearing.contains(verb), everything.contains(Array(rest)) { return .clear(.everything) }
        guard let (thing, end) = thing(in: rest) else { return nil }
        if clearing.contains(verb) || removing.contains(verb) || verb == taking {
            return (verb == taking ? gone.contains(Array(end)) : end.isEmpty) ? scope(of: thing, removing.contains(verb)).map(MarkWish.clear) : nil
        }
        let isToStay = keeping.contains(verb) || letting.contains(verb) || verb == leaving
        return isToStay && stays(thing, verb, Array(end), isAnswer: isAnswer) ? .keep : nil
    }

    private static func scope(of thing: Thing, _ isRemoving: Bool) -> MarkWish.Scope? {
        switch thing {
        case .mark: .mark
        case .marks: .marks
        case .it, .that: isRemoving ? nil : .that
        case .all: isRemoving ? nil : .marks
        case .vague: nil
        }
    }

    /// Whether it is to stay. "Leave it" means never mind, so that needs a place.
    private static func stays(_ thing: Thing, _ verb: String, _ said: [String], isAnswer: Bool) -> Bool {
        var end = said
        if letting.contains(verb) {
            guard end.first == "stay" else { return false }
            end = Array(end.dropFirst())
        }
        if let time = times.first(where: { end.suffix($0.count) == $0[...] }) { end = end.dropLast(time.count) }
        if end.isEmpty { return verb != leaving && !(letting.contains(verb) && thing == .it) && !(isAnswer && [.it, .that].contains(thing)) }
        return places.contains(end) || (vaguePlaces.contains(end) && thing != .it && thing != .all)
    }

    // MARK: - Half sentences

    /// Whether a sentence that is still being said is such a wish, or can become one with more words. The last word may be cut off.
    /// - Parameter marks: The names of those that are up, for "clear the Share ring".
    public static func mayBecomeWish(_ soFar: String, among marks: [MarkName] = []) -> Bool {
        let words = soFar.spokenWords.drop(while: before.contains), known = vocabulary.union(MarkName.words(for: marks))
        guard words.first != "do", words.first != "dont" else { return words.count == 1 || withoutRefusal(words).map { mayBegin($0, known) } ?? false }
        return mayBegin(words, known) || (words.count == 1 && "dont".hasPrefix(words.first ?? ""))
    }

    private static func mayBegin(_ words: Words, _ known: Set<String>) -> Bool {
        guard let first = words.first, let last = words.last else { return true }
        guard words.count <= longest, words.dropLast().allSatisfy(known.contains), known.contains(where: { $0.hasPrefix(last) }) else { return false }
        return verbs.contains { words.count == 1 ? $0.hasPrefix(first) : $0 == first }
    }

    // MARK: - Pieces

    private static func phrases(_ texts: String...) -> [[String]] { texts.map(\.spokenWords) }

    /// Without what changes nothing around it.
    static func core(of sentence: String) -> Words {
        let words = sentence.spokenWords.drop(while: before.contains)
        return words.prefix(words.reversed().drop(while: after.contains).count)
    }

    static func withoutRefusal(_ words: Words) -> Words? {
        if words.first == "dont" { return words.dropFirst() }
        return words.starts(with: ["do", "not"]) ? words.dropFirst(2) : nil
    }

    /// "Get rid of" is "remove".
    private static func verb(of words: Words) -> (String, Words)? {
        if words.starts(with: riddance) { return ("remove", words.dropFirst(riddance.count)) }
        return words.first.map { ($0, words.dropFirst()) }
    }

    /// What a sentence wants gone, whatever that is.
    static func unwanted(in words: Words) -> Words? {
        guard let (verb, rest) = verb(of: words) else { return nil }
        if clearing.contains(verb) || removing.contains(verb) { return rest }
        guard verb == taking, let end = gone.first(where: { rest.suffix($0.count) == $0[...] }) else { return nil }
        return rest.dropLast(end.count)
    }

    /// What comes right after the verb, and the words behind it.
    private static func thing(in words: Words) -> (Thing, Words)? {
        for (phrases, thing) in [(several, Thing.that), (all, .all)] {
            if let phrase = phrases.first(where: { words.starts(with: $0) }) { return (thing, words.dropFirst(phrase.count)) }
        }
        let named = words.first == "all" ? words.dropFirst() : words
        guard let first = named.first else { return nil }
        if bare.contains(first) { return (.marks, named.dropFirst()) }
        if owners.contains(first), let noun = named.dropFirst().first {
            let rest = named.dropFirst(2)
            if many.contains(noun) || (one.contains(noun) && first == "your") { return (.marks, rest) }
            if one.contains(noun) { return (.mark, rest) }
            if vague.contains(noun) { return (.vague, rest) }
            if noun == "one", ["that", "this"].contains(first) { return (.that, rest) }
        }
        guard words.first == first, pointers.contains(first) else { return nil }
        return (["it", "them"].contains(first) ? .it : .that, words.dropFirst())
    }
}
