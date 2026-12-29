/// An app on this Mac, or a page on the web, by the name the user would say.
public struct AppName: Hashable, Sendable {
    public let name: String
    public let isRunning: Bool
    /// As it is said. Worked out once, because there are hundreds of apps and every word that is heard is compared with them.
    public let words: [String]
    /// Of a page. Nil for an app.
    public let address: String?

    public init(name: String, isRunning: Bool) { self.init(name: name, isRunning: isRunning, address: nil) }

    /// A page needs nothing but the browser, so it can always come up at once.
    public init(name: String, address: String) { self.init(name: name, isRunning: true, address: address) }

    private init(name: String, isRunning: Bool, address: String?) {
        (self.name, self.isRunning, self.address) = (name, isRunning, address)
        words = SpokenWords(name).words
    }
}

/// Finds the app in a request that starts with opening it: "open Notes", "please switch to Safari and scroll down".
///
/// This is the only thing Wisp does before the user has finished talking, so it has to be plain. The request must begin with
/// it, the name must be complete, and after the name there may only be the end or an "and". "Open mail from Anna", "how do I
/// open Notes" and "what is Notes" find nothing, and neither does a request with a word in it that can take it back. The idea of plain rules instead of a model, and part of the wording, are from Freefall's
/// `instant.py`; see THIRD_PARTY.md.
public enum ClearlyNamedApp {
    private static let courtesies = [
        ["please"], ["hey", "wisp"], ["wisp"], ["can", "you"], ["could", "you"], ["okay"], ["ok"], ["now"], ["bitte"],
    ]
    private static let verbs = [["open"], ["launch"], ["switch", "to"], ["öffne"], ["ouvre"], ["abre"], ["打", "开"]]
    private static let articles: Set<String> = ["the", "my"]
    private static let nouns: Set<String> = ["app", "application"]
    private static let connectors: Set<String> = [
        "and", "then", "please", "und", "dann", "bitte", "et", "puis", "y", "luego", "并", "然",
    ]
    /// With one of these somewhere the user may not want it after all. Most of the time it is about something else, and then the app only
    /// opens a little later, with the answer.
    private static let refusals: Set<String> = [
        "not", "no", "nope", "never", "cannot", "without", "stop", "wait", "cancel", "instead", "actually", "nevermind", "mind", "sorry",
        "nicht", "nein", "kein", "keine", "doch", "pas", "non", "ne", "sin", "nunca", "不", "别",
    ]
    /// People say "Chrome" and "Word".
    private static let makers: Set<String> = ["google", "microsoft", "adobe"]

    /// Whether the words begin with opening something, whatever it is.
    static func isAsked(in spoken: SpokenWords) -> Bool { afterVerb(spoken.words[...]) != nil }

    public static func find(in text: String, among apps: [AppName], language: String = "en") -> AppName? {
        find(in: SpokenWords(text, language: language), among: apps)?.app
    }

    /// The app, if opening it is all that the words ask for.
    public static func only(in text: String, among apps: [AppName], language: String = "en") -> AppName? {
        find(in: SpokenWords(text, language: language), among: apps).flatMap { $0.isFollowed ? nil : $0.app }
    }

    struct Match {
        let app: AppName
        /// Whether the request goes on after the name.
        let isFollowed: Bool
    }

    static func find(in spoken: SpokenWords, among apps: [AppName]) -> Match? {
        guard !apps.isEmpty, let request = afterVerb(spoken.words[...]), !spoken.words.contains(where: isRefusal) else { return nil }
        let rest = request.first.map(articles.contains) ?? false ? request.dropFirst() : request
        let pages = apps.filter { $0.address != nil }, apps = apps.filter { $0.address == nil }
        return match(rest, among: apps, by: \.words) ?? match(rest, among: apps) { withoutMaker($0.words) } ?? page(rest, among: pages)
    }

    /// "Open Overleaf and compile my thesis". A page alone is opened without any help, and what is searched for or played there has an address of its own, which Claude
    /// knows and which would be a second tab. So the word after the "and" has to be there, too.
    private static func page(_ words: ArraySlice<String>, among pages: [AppName]) -> Match? {
        guard let match = match(words, among: pages, by: \.words), match.isFollowed else { return nil }
        guard let next = words.dropFirst(match.app.words.count).first(where: { !connectors.contains($0) }), !searches.contains(next) else { return nil }
        return match
    }
    private static let searches: Set<String> = [
        "search", "find", "look", "google", "play", "watch", "listen", "show", "get", "go", "type", "put", "enter", "translate", "suche", "such", "finde", "spiel", "zeig", "cherche", "trouve",
        "busca",
    ]

    private static func isRefusal(_ word: String) -> Bool { refusals.contains(word) || word.hasSuffix("n't") || word == "dont" }

    private static func afterVerb(_ words: ArraySlice<String>) -> ArraySlice<String>? {
        if let courtesy = courtesies.first(where: words.starts(with:)) { return afterVerb(words.dropFirst(courtesy.count)) }
        return verbs.first(where: words.starts(with:)).map { words.dropFirst($0.count) }
    }

    /// The app with the longest name that fits, unless there are two of them.
    private static func match(
        _ words: ArraySlice<String>, among apps: [AppName], by naming: (AppName) -> [String]
    ) -> Match? {
        let fitting = apps.map { (app: $0, words: naming($0)) }.filter { !$0.words.isEmpty && words.starts(with: $0.words) }
        guard let longest = fitting.map(\.words.count).max() else { return nil }
        let best = fitting.filter { $0.words.count == longest }.map(\.app)
        guard Set(best.map(\.name)).count == 1, let app = best.first(where: \.isRunning) ?? best.first else { return nil }
        let after = words.dropFirst(longest)
        let rest = after.first.map(nouns.contains) ?? false ? after.dropFirst() : after
        guard let next = rest.first else { return Match(app: app, isFollowed: false) }
        return connectors.contains(next) ? Match(app: app, isFollowed: true) : nil
    }

    public static func withoutMaker(_ words: [String]) -> [String] {
        guard words.count > 1, let first = words.first, makers.contains(first) else { return [] }
        return Array(words.dropFirst())
    }
}
