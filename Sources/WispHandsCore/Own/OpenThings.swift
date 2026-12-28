import HeadStartCore

/// Everything of one kind that can be opened, by the letters of its name: "text edit" and "TextEdit" have the same.
struct OpenThings {
    enum Found { case one(OpenWish), several, none }

    private struct Thing {
        let key: String
        let wish: OpenWish
        /// What is really called this comes before what people only call that, such as Google Chrome.
        var isFullName = true
        /// "Open my Projects folder". Without that word it could be anything.
        var needsKind = false
    }

    private static let wordsAfter: Set<String> = [
        "app", "application", "folder", "directory", "website", "web", "site", "page", "homepage", "please", "for", "me", "now", "wisp", "thanks", "thank", "you", "ok", "okay",
    ]

    private let kind: OpenPhrase.Kind
    private let things: [Thing]

    /// - Parameter isPage: "The GitHub page", which is not the front page of that site.
    init(_ kind: OpenPhrase.Kind, _ names: OpenNames, isPage: Bool = false) {
        self.kind = kind
        things = switch kind {
        case .app: names.apps().flatMap(Self.keys)
        case .folder: Self.usualFolders + names.folders().map { Thing(key: Self.letters(SpokenWords($0.name).words[...]), wish: OpenWish(address: $0.path, name: $0.name), needsKind: true) }
        case .site: isPage ? [] : KnownSites.all.flatMap { site in site.keys.map { Thing(key: $0, wish: OpenWish(address: site.address, name: site.name)) } }
        case .board: names.boards().map { Thing(key: Self.letters(SpokenWords($0).words[...]), wish: OpenWish(address: "", name: $0, isBoard: true)) }.filter { !$0.key.isEmpty }
        }
    }

    /// - Parameter isKindSaid: "The music folder", and not only "music".
    func called(_ words: ArraySlice<String>, isKindSaid: Bool) -> Found {
        if kind == .site, words.count == 1, let word = words.first, let link = Self.link(to: word) { return .one(.page(link)) }
        let said = Self.letters(words), fitting = things.filter { $0.key == said && (isKindSaid || !$0.needsKind) }
        let best = fitting.contains(where: \.isFullName) ? fitting.filter(\.isFullName) : fitting
        guard let first = best.first else { return .none }
        // The same app can be known by the name of its file and by the one that is shown.
        let isOne = kind != .app || Set(best.map { $0.wish.app?.words.joined() }).count == 1
        return isOne ? .one(best.first { $0.wish.app?.isRunning == true }?.wish ?? first.wish) : .several
    }

    /// Whether one of the names begins with these words.
    func beginWith(_ words: ArraySlice<String>) -> Bool {
        let all = Self.letters(words)
        return things.contains { $0.key.hasPrefix(all) }
    }

    /// - Parameter words: What was said after "open" so far, and perhaps more than the name.
    func mayBeCalled(_ words: ArraySlice<String>) -> Bool {
        (1 ... max(words.count, 1)).contains { count in
            guard words.dropFirst(count).allSatisfy(Self.wordsAfter.contains) else { return false }
            let name = words.prefix(count), said = Self.letters(name)
            return things.contains { $0.key == said } || kind == .site && name.count == 1 && Self.link(to: name.first ?? "") != nil
        }
    }

    // MARK: - Names

    /// "Math-12a" is said as three words. The dot of "zoom.us" stays.
    private static func letters(_ words: ArraySlice<String>) -> String { words.joined().filter { $0.isLetter || $0.isNumber || $0 == "." } }

    /// "Example.com" with nothing after it.
    private static func link(to word: String) -> String? {
        do { return try OpenRequest.site(named: word)?.absoluteString } catch { return nil }  // none that may be opened
    }

    private static let usualFolders: [Thing] = [
        ("Desktop", false), ("Documents", false), ("Downloads", false), ("Pictures", false), ("Movies", false), ("Applications", false), ("Music", true), ("Home", true),
    ].compactMap { name, needsKind in
        // `OpenRequest` knows where they are.
        guard case let .folder(path)? = try? OpenRequest.reading(name + " folder") else { return nil }
        return Thing(key: name.lowercased(), wish: OpenWish(address: path, name: name), needsKind: needsKind)
    }

    private static func keys(of app: AppName) -> [Thing] {
        let full = letters(app.words[...]), wish = OpenWish.app(app)
        let short = [ClearlyNamedApp.withoutMaker(app.words), withoutEdition(app.words)].map { letters($0[...]) }.filter { !$0.isEmpty } + (otherNames[full] ?? [])
        return [Thing(key: full, wish: wish)] + short.map { Thing(key: $0, wish: wish, isFullName: false) }
    }

    /// What people leave out: "QuickTime", "Pages", "Zoom".
    private static let editions = [["creator", "studio"], ["player"], ["pro"], ["browser"], ["beta"]]

    private static func withoutEdition(_ words: [String]) -> [String] {
        if words.count == 1, let dot = words[0].firstIndex(of: ".") { return [String(words[0][..<dot])] }
        guard let edition = editions.first(where: { words.count > $0.count && words.suffix($0.count).elementsEqual($0) }) else { return [] }
        return words.dropLast(edition.count)
    }

    private static let otherNames = [
        "visualstudiocode": ["vscode"], "systemsettings": ["systempreferences"], "messages": ["imessage", "imessages"], "music": ["applemusic", "itunes"], "tv": ["appletv"],
    ]
}
