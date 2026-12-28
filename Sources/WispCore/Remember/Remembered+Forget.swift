/// What a sentence takes off the list. One word in common is never enough: "forget about the email" mostly means one that is being written.
public extension Remembered {
    enum Found: Equatable, Sendable {
        case nothing
        case these([Place])
        /// Something could be meant. The person has to say or click which.
        case unclear
    }

    func found(_ text: String, by naming: RememberWish.Naming) -> Found {
        switch naming {
        case .words: return one(of: withWords(of: text))
        case .wish: return one(of: wishes(like: text))
        case .app: return notes(for: text).map(Found.these) ?? about(text)
        case .subject: return notes(called: text).map(Found.these) ?? about(text)
        }
    }

    private func one(of places: [Place]) -> Found { places.isEmpty ? .nothing : places.count == 1 ? .these(places) : .unclear }

    /// The very same words, or else everything that has all the words that matter.
    private func withWords(of text: String) -> [Place] {
        if let same = places.first(where: { Self.isSame($0.text, text) }) { return [same] }
        let wanted = Self.telling(text)
        guard !wanted.isEmpty else { return [] }
        return places.filter { wanted.isSubset(of: Self.telling($0.said + " " + ($0.app ?? ""))) && Self.isNo($0.said) == Self.isNo(text) }
    }

    /// "Stop answering in French" takes off "Answer in French". It leaves "Never use emojis" alone when somebody says "stop using emojis".
    private func wishes(like text: String) -> [Place] {
        let wanted = Self.meant(text)
        guard !wanted.isEmpty else { return [] }
        return places.filter { !Self.isNo($0.said) && SaidBack($0.said)?.isWish ?? false && wanted.isSubset(of: Self.meant($0.said)) }
    }

    /// All there is for an app, if this is its name.
    private func notes(for text: String) -> [Place]? {
        let name = SaidWords(text).small
        return apps.first { $0.app.names.contains(name) }.map { entry in entry.notes.map { .note($0, app: entry.app.name) } }
    }

    /// "Forget about Mail", with a capital letter. "The mail" is something else.
    private func notes(called text: String) -> [Place]? { SaidWords(text).words.first?.isCapital ?? false ? notes(for: text) : nil }

    /// What is only about this goes. If it is just mentioned, somebody has to look.
    private func about(_ text: String) -> Found {
        let wanted = Self.telling(text), isOwn = SaidWords(text).words.first?.small == "my"
        guard !wanted.isEmpty else { return .nothing }
        if wanted == ["name"], isOwn, case let names = places.filter({ Self.isName($0.text) }), !names.isEmpty { return .these(names) }
        let mentioned = places.filter { wanted.isSubset(of: Self.telling($0.said)) }
        let whole = mentioned.filter { Self.isWhole(text, subjectOf: $0.said) }
        return whole.count == 1 ? .these(whole) : mentioned.isEmpty ? .nothing : .unclear
    }

    // MARK: - Words

    private static let verbs: Set<String> = [
        "is", "are", "was", "were", "has", "works", "lives", "likes", "goes", "starts", "ends", "can", "can't", "doesn't", "will", "should", "means",
    ]
    private static let articles: Set<String> = ["a", "an"]

    /// "Anna" in "Anna is my sister", "my email" in "My email is ...", and "Arc" in "I use Arc".
    private static func isWhole(_ thing: String, subjectOf text: String) -> Bool {
        let thing = SaidWords(thing).small.filter { !articles.contains($0) }, words = SaidWords(text).small
        guard let first = words.first, let own = thing.first else { return false }
        if RememberedClause.firstPerson.contains(first), first != "my" { return words.dropFirst(2) == thing[...] || words.dropFirst() == thing[...] }
        let subject = Array(words.prefix { !verbs.contains($0) })
        guard subject.count < words.count else { return false }
        // "My sister" is enough for "my sister's name".
        guard own == "my" else { return subject == thing }
        return first == "my" && Set(thing).isSubset(of: subject.flatMap { [$0, $0.replacing("'s", with: "")] })
    }

    /// The words that tell one thing from another.
    private static func telling(_ text: String) -> Set<String> {
        let empty: Set<String> = [
            "a", "an", "the", "that", "is", "am", "are", "was", "to", "in", "on", "with", "for", "it", "me", "mine", "how", "what", "about", "so",
            "always", "being",
        ]
        return Set(SaidWords(text).small.filter { !empty.contains($0) && !RememberedClause.firstPerson.contains($0) })
    }

    /// The same with verbs as they stand in a wish.
    private static func meant(_ text: String) -> Set<String> {
        let saying: Set<String> = ["speak", "talk", "reply"]
        return Set(telling(text).map(stem).map { saying.contains($0) ? "answer" : $0 })
    }

    private static let no: Set<String> = ["never", "don't", "not", "no", "avoid", "stop", "without", "can't"]

    private static func isNo(_ text: String) -> Bool { !SaidWords(text).small.hasNone(of: no) }

    /// "Answer" for "answering", "use" for "using", "skip" for "skipping".
    internal static func stem(_ word: String) -> String {
        guard word.hasSuffix("ing"), word.count > 4 else { return word }
        let short = String(word.dropLast(3)), isDoubled = short.count > 3 && short.last == short.dropLast().last && short.last != "l"
        return [short, short + "e", isDoubled ? String(short.dropLast()) : short].first { StyleWords.goesOn(with: $0) } ?? short
    }
}
