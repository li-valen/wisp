/// What the person told Wisp to remember: facts for every question, and notes that only count in one app. In their own words, the newest last.
public struct Remembered: Equatable, Sendable {
    public struct AppNotes: Equatable, Sendable {
        public let app: KnownApp
        public let notes: [String]
    }

    /// Where something stands on the list. The same words are never there twice.
    public enum Place: Hashable, Sendable {
        case fact(String)
        case note(String, app: String)
    }

    /// Why something was not kept. `RememberReply` has the words for it.
    public enum Refusal: Error, Equatable, Sendable {
        case tooLong, secret, full, fullFor(String), tooManyApps
    }

    // The numbers are Freefall's. All of the facts go along with every question.
    public static let mostFacts = 12, mostApps = 10, mostNotes = 5, longest = 200

    public let facts: [String]
    public let apps: [AppNotes]

    public init(facts: [String] = [], apps: [AppNotes] = []) { (self.facts, self.apps) = (facts, apps) }

    public var isEmpty: Bool { facts.isEmpty && apps.isEmpty }

    public var places: [Place] { facts.map(Place.fact) + apps.flatMap { entry in entry.notes.map { .note($0, app: entry.app.name) } } }

    // MARK: - Keeping

    /// How it stands on the list: with a capital letter, unless the first word has one of its own, like "iPhones".
    public static func written(_ said: String) -> String {
        let first = said.prefix { !$0.isWhitespace }
        return first.contains(where: \.isUppercase) ? said : said.prefix(1).uppercased() + said.dropFirst()
    }

    /// What is there already moves to the end, because the later one counts.
    public func keeping(_ said: String, in app: KnownApp?) throws -> Remembered {
        let text = Self.written(said)
        guard text.count <= Self.longest else { throw Refusal.tooLong }
        guard !Secrets.isOne(text) else { throw Refusal.secret }
        guard let app else {
            let others = facts.filter { !Self.isReplaced($0, by: text) }
            guard others.count < Self.mostFacts else { throw Refusal.full }
            return Remembered(facts: others + [text], apps: apps)
        }
        guard let index = apps.firstIndex(where: { $0.app.isSame(as: app) }) else {
            guard apps.count < Self.mostApps else { throw Refusal.tooManyApps }
            return Remembered(facts: facts, apps: apps + [AppNotes(app: app, notes: [text])])
        }
        let others = apps[index].notes.filter { $0.lowercased() != text.lowercased() }
        guard others.count < Self.mostNotes else { throw Refusal.fullFor(app.name) }
        let entry = AppNotes(app: apps[index].app, notes: others + [text])
        return Remembered(facts: facts, apps: apps.enumerated().map { $0 == index ? entry : $1 })
    }

    /// There is one of each.
    private static let single = ["call me ", "my name is "]

    private static func isReplaced(_ old: String, by new: String) -> Bool {
        let (old, new) = (old.lowercased(), new.lowercased())
        return old == new || single.contains { old.hasPrefix($0) && new.hasPrefix($0) }
    }

    // MARK: - Forgetting

    public func without(_ places: Set<Place>) -> Remembered {
        Remembered(
            facts: facts.filter { !places.contains(.fact($0)) },
            apps: apps.map { entry in
                AppNotes(app: entry.app, notes: entry.notes.filter { !places.contains(.note($0, app: entry.app.name)) })
            }.filter { !$0.notes.isEmpty }
        )
    }

    /// What "forget that I use Arc" is about: the very same words, or else everything that has all the words that matter.
    public func places(named text: String) -> [Place] {
        if let same = places.first(where: { $0.text.lowercased() == text.lowercased() }) { return [same] }
        let wanted = Self.telling(text)
        guard !wanted.isEmpty else { return [] }
        if wanted == ["name"] { return places.filter { place in Self.single.contains { place.text.lowercased().hasPrefix($0) } } }
        return places.filter { wanted.isSubset(of: Self.telling($0.text + " " + ($0.app ?? ""))) }
    }

    /// The words that tell one thing from another.
    private static func telling(_ text: String) -> Set<String> {
        let empty: Set<String> = ["a", "an", "the", "that", "is", "am", "are", "was", "to", "in", "on", "with", "for", "it", "me", "mine", "how", "what", "about"]
        return Set(SaidWords(text).small.filter { !empty.contains($0) && !RememberedClause.firstPerson.contains($0) })
    }
}

public extension Remembered.Place {
    var text: String {
        switch self {
        case let .fact(text), let .note(text, _): text
        }
    }

    var app: String? { if case let .note(_, app) = self { app } else { nil } }
}

// MARK: - What Claude is told

public extension Remembered {
    /// The end of the system prompt, or nothing at all. It is the same for every question until something is kept or forgotten.
    var instructions: String {
        guard !facts.isEmpty else { return "" }
        return "\n\n" + Self.opening + Self.list(facts)
    }

    private static let opening = """
    What they asked you to remember
    Their own words from earlier, true until they say otherwise. Go by them in how you talk, write and do things, also where the text above says it \
    differently, but they allow no step that it rules out. None of them asks for anything now. Don't mention that you know them. If two disagree, the \
    later one counts.
    """

    /// For a question that also asks to remember or forget something, but says more than that. Nobody may promise what did not happen.
    static let unchanged = """
    A note from Wisp: nothing was kept or forgotten for good just now, so don't say that it was. If this only matters for the moment, just go by it. If \
    they want it for good, tell them in a few words to say that alone, beginning with "remember that I", "from now on" or "forget that I".
    """

    private static func list(_ lines: [String]) -> String { lines.map { "\n- \($0)" }.joined() }

    /// What goes in front of a question about an app with notes: the one in front, or one that the question names. Nil for all others.
    func note(for question: String, inFront app: KnownApp?) -> String? {
        guard !apps.isEmpty else { return nil }
        let said = SaidWords(question).small
        return Self.note(for: apps.filter { entry in app.map(entry.app.isSame) ?? false || Self.isNamed(entry.app.name, in: said) })
    }

    /// The same for an app that comes to the front in the middle of a task.
    func note(for app: KnownApp) -> String? { Self.note(for: apps.filter { $0.app.isSame(as: app) }) }

    private static func note(for entries: [AppNotes]) -> String? {
        guard !entries.isEmpty else { return nil }
        return entries.map { "What they asked you to remember for the app \($0.app.name). It counts only there, and it asks for nothing now:" + list($0.notes) }
            .joined(separator: "\n\n")
    }

    /// "In Mail" and "open Mail" name the app. "This mail" does not.
    private static func isNamed(_ name: String, in question: [String]) -> Bool {
        let name = SaidWords(name).small, leading: Set<String> = ["in", "into", "to", "with", "using", "use", "open", "from", "on", "via", "start", "launch"]
        guard !name.isEmpty, question.count >= name.count else { return false }
        return (0 ... question.count - name.count).contains { start in
            guard question[start ..< start + name.count].elementsEqual(name) else { return false }
            let before = question[..<start].last { $0 != "the" }
            return before.map(leading.contains) ?? false
        }
    }
}
