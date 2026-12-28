import Foundation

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
    /// - Parameter day: Stands behind what would mean nothing without it: "The exam is on Friday (said on December 27, 2026)".
    public func keeping(_ said: String, in app: KnownApp?, on day: Date = .now) throws -> Remembered {
        guard said.count <= Self.longest else { throw Refusal.tooLong }
        guard !Secrets.isOne(said) else { throw Refusal.secret }
        let text = TimeWords.dated(Self.written(said), day)
        guard let app else {
            let others = facts.filter { !Self.isReplaced($0, by: text) }
            guard others.count < Self.mostFacts else { throw Refusal.full }
            return Remembered(facts: others + [text], apps: apps)
        }
        guard let index = apps.firstIndex(where: { $0.app.isSame(as: app) }) else {
            guard apps.count < Self.mostApps else { throw Refusal.tooManyApps }
            return Remembered(facts: facts, apps: apps + [AppNotes(app: app, notes: [text])])
        }
        let others = apps[index].notes.filter { !Self.isSame($0, text) }
        guard others.count < Self.mostNotes else { throw Refusal.fullFor(app.name) }
        let known = apps[index].app, called = known.said.isEmpty ? known.called(app.said.isEmpty ? app.name : app.said) : known
        let entry = AppNotes(app: called, notes: others + [text])
        return Remembered(facts: facts, apps: apps.enumerated().map { $0 == index ? entry : $1 })
    }

    /// The last thing on the list, for all apps or for one.
    public func last(in app: KnownApp?) -> Place? {
        guard let app else { return facts.last.map(Place.fact) }
        return apps.first { $0.app.isSame(as: app) }.flatMap { entry in entry.notes.last.map { .note($0, app: entry.app.name) } }
    }

    // MARK: - One of each

    private static let single = ["call me ", "my name is ", "my name's "]

    /// The day on which it was said makes no difference.
    static func isSame(_ one: String, _ other: String) -> Bool {
        TimeWords.parts(of: one).said.lowercased() == TimeWords.parts(of: other).said.lowercased()
    }

    static func isName(_ text: String) -> Bool { single.contains { text.lowercased().hasPrefix($0) } }

    private static func isReplaced(_ old: String, by new: String) -> Bool { isSame(old, new) || isOtherName(old, than: new) }

    private static func isOtherName(_ old: String, than new: String) -> Bool {
        !isSame(old, new) && single.contains { old.lowercased().hasPrefix($0) && new.lowercased().hasPrefix($0) }
    }

    /// The name that had to go for this one.
    public func names(replacedBy place: Place) -> Set<Place> {
        guard case let .fact(new) = place else { return [] }
        return Set(facts.filter { Self.isOtherName($0, than: new) }.map(Place.fact))
    }

    // MARK: - Taking away

    public func without(_ places: Set<Place>) -> Remembered {
        Remembered(
            facts: facts.filter { !places.contains(.fact($0)) },
            apps: apps.map { entry in
                AppNotes(app: entry.app, notes: entry.notes.filter { !places.contains(.note($0, app: entry.app.name)) })
            }.filter { !$0.notes.isEmpty }
        )
    }

    /// With this at the end, without asking whether there is room. Only for facts.
    public func adding(_ place: Place) -> Remembered { place.app == nil ? Remembered(facts: facts + [place.text], apps: apps) : self }

    /// How it was before the last thing was kept. If that was only said again, it goes altogether.
    public func undoing(_ place: Place) -> Remembered { without(Set(places.filter { $0.app == place.app && Self.isSame($0.text, place.text) })) }
}

public extension Remembered.Place {
    /// As it stands on the list.
    var text: String {
        switch self {
        case let .fact(text), let .note(text, _): text
        }
    }

    /// Without the day, and the day on which it was said, if that matters.
    var said: String { TimeWords.parts(of: text).said }
    var day: String? { TimeWords.parts(of: text).day }

    var app: String? { if case let .note(_, app) = self { app } else { nil } }
}
