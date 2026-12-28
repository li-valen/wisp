// Which sentences open something, and that a name nobody knows is for Claude, comes from Freefall's instant.py and open_links.py (MIT, see THIRD_PARTY.md).
import Foundation
import HeadStartCore

/// What can be opened by its name at this moment. Only asked for once a sentence begins with opening something.
public struct OpenNames {
    public struct Folder: Equatable, Sendable {
        public let name: String
        /// Beginning with "~" or "/".
        public let path: String

        public init(name: String, path: String) { (self.name, self.path) = (name, path) }
    }

    public let apps: () -> [AppName]
    public let folders: () -> [Folder]
    /// The titles of what Wisp has drawn.
    public let boards: () -> [String]

    public init(apps: @escaping () -> [AppName], folders: @escaping () -> [Folder], boards: @escaping () -> [String] = { [] }) {
        (self.apps, self.folders, self.boards) = (apps, folders, boards)
    }
}

public struct OpenWish: Equatable, Sendable {
    /// For `HandCommand.open`, unless it is a board. The name of an app ends with ".app", so that it is never taken for a site or a folder.
    public let address: String
    /// What it is called, to tell the person about it.
    public let name: String
    /// Nil for pages and folders.
    public var app: AppName?
    /// One of Wisp's own, which is no matter for the hands.
    public var isBoard = false

    static func app(_ app: AppName) -> OpenWish { OpenWish(address: app.name + ".app", name: app.name, app: app) }
    static func page(_ link: String) -> OpenWish { OpenWish(address: link, name: URLComponents(string: link)?.host ?? "The page") }
    static func folder(_ path: String) -> OpenWish { OpenWish(address: path, name: (path as NSString).lastPathComponent) }
}

/// "Open Notes", "switch to Safari", "open github.com", "open YouTube", "open my Projects folder": whole sentences that open one thing.
///
/// A name that is no app, page, folder or board is for Claude, and so is anything that says more: "open Notes and write a list".
public enum OpenWords {
    /// - Parameters:
    ///   - isSpoken: The recognizer ends a sentence with a full stop, which is no part of an address then.
    ///   - language: The one that was listened for, such as "en".
    public static func wish(in sentence: String, isSpoken: Bool, among names: OpenNames, language: String = "en") -> OpenWish? {
        guard let phrase = OpenPhrase(sentence, isSpoken: isSpoken, language: language), !phrase.object.isEmpty, !phrase.isOnScreen else { return nil }
        if let link = phrase.link {
            let isFolder = OpenPhrase.isPath(link)
            guard phrase.object == [OpenPhrase.addressWord], phrase.kinds.contains(isFolder ? .folder : .site) else { return nil }
            return isFolder ? .folder(link) : .page(link)
        }
        // First as the app that comes forward while the person still talks, or the two could mean different ones.
        if phrase.kinds.contains(.app), let app = ClearlyNamedApp.only(in: phrase.text, among: names.apps(), language: language) { return .app(app) }
        for kind in phrase.kinds {
            switch OpenThings(kind, names, isPage: phrase.isPage).called(phrase.object, isKindSaid: phrase.noun != nil) {
            case let .one(wish): return wish
            case .several: return nil
            case .none: continue
            }
        }
        return nil
    }

    /// Whether one can begin with this word, as `InstantWords.plain` writes it.
    static func mayBegin(with word: String) -> Bool { OpenPhrase.firstWords.contains(word) || word.hasPrefix("打") }

    /// Whether a sentence that is still being said opens something, or can do so with more words. Yes when in doubt.
    public static func mayBecomeWish(_ soFar: String, among names: OpenNames, language: String = "en") -> Bool {
        guard let phrase = OpenPhrase(soFar, isSpoken: true, language: language) else { return OpenPhrase.mayBegin(soFar, language: language) }
        if phrase.object.isEmpty && phrase.noun == nil || phrase.link != nil || phrase.mayBecomeAddress { return true }
        return phrase.allKinds.contains { kind in
            let things = OpenThings(kind, names, isPage: phrase.isPage)
            return things.beginWith(phrase.said) || (kind == .site || !phrase.isPage) && things.mayBeCalled(phrase.said)
        }
    }
}

// MARK: - The sentence

/// The parts of a sentence that opens something.
struct OpenPhrase {
    enum Verb {
        case any
        /// "Launch", "switch to". Not "start": "start music" wants to hear some.
        case app
        /// "Go to". "Go to Downloads" can be a button on a page, so this only means pages.
        case page
    }
    enum Kind { case app, folder, site, board }

    /// Stands for an address, which would be torn apart as words.
    static let addressWord = "qqaddress"
    private static let longestSpokenAddress = 6
    /// So much of a sentence tells whether it opens anything.
    private static let beginning = 60

    private static let verbs = Phrases<Verb>([
        ("open up?", .any), ("öffne|ouvre|ouvrir|abre|abrir", .any), ("launch", .app), ("start up", .app), ("bring up", .app), ("switch over? to", .app), ("go to", .page), ("take me to", .page),
    ])
    static let firstWords = Set(verbs.firstWords.flatMap(InstantWords.plain))
    /// "打开微信" has no blanks. `SpokenWords` splits it.
    private static let joinedVerb = ["打", "开"]
    private static let nouns = Phrases<Kind>([
        ("app|application", .app), ("folder|directory", .folder), ("website|site|page|homepage", .site), ("web site|page", .site),
    ])
    private static let articles: Set<String> = ["the", "my"]
    private static let things: Set<String> = [
        "preview", "screenshot", "home", "phone", "journal", "tips", "games", "news", "clock", "siri", "console",
        // A panel in an editor, a list in a chat, a link on the page of a course.
        "terminal", "cursor", "messages", "mail", "photos", "contacts", "passwords", "books", "shortcuts", "notes",
    ]

    let verb: Verb
    /// The words of the name.
    let object: ArraySlice<String>
    /// The same with what comes after the name: "github website please".
    let said: ArraySlice<String>
    /// What the person calls it: "the Notes app", "my Projects folder".
    let noun: Kind?
    /// "Open the preview", "open the screenshot": there are apps of these names, but this is a button or a file.
    let isOnScreen: Bool
    /// "The GitHub page" is the one of something, such as a project, and only a site if an address was said.
    let isPage: Bool
    /// An address with a path or a scheme, or the path of a folder.
    let link: String?
    /// The whole sentence without what is only polite.
    let text: String

    init?(_ sentence: String, isSpoken: Bool, language: String) {
        guard sentence.utf16.count <= LineLimits.urlCharacters + Self.beginning,
              Self.verb(in: Self.words(of: String(sentence.prefix(Self.beginning)), language)) != nil else { return nil }
        let (plain, link) = Self.takingOutAddress(of: sentence, isSpoken: isSpoken)
        let words = Self.words(of: plain, language)
        guard let (verb, length) = Self.verb(in: words) else { return nil }
        let rest = words.dropFirst(length), said = rest.first.map(Self.articles.contains) ?? false ? rest.dropFirst() : rest
        let name = InstantWords.ending(said)
        let noun = [2, 1].lazy.compactMap { count in Self.nouns.next(in: name.suffix(count)).flatMap { $0.length == count ? $0 : nil } }.first
        (self.verb, self.link, self.said, self.noun) = (verb, link, said, noun?.value)
        isOnScreen = noun == nil && rest.first == "the" && name.count == 1 && name.first.map(Self.things.contains) ?? false
        isPage = noun != nil && name.last == "page"
        object = Self.joiningAddress(in: name.dropLast(noun?.length ?? 0))
        text = InstantWords.ending(words).joined(separator: " ")
    }

    private static func words(of text: String, _ language: String) -> ArraySlice<String> { InstantWords.beginning(SpokenWords(text, language: language).words) }

    private static func verb(in words: ArraySlice<String>) -> (Verb, Int)? {
        verbs.next(in: words).map { ($0.value, $0.length) } ?? (words.starts(with: joinedVerb) ? (.any, joinedVerb.count) : nil)
    }

    /// Whether these are only the first words of one, such as "switch over".
    static func mayBegin(_ soFar: String, language: String) -> Bool {
        let words = words(of: String(soFar.prefix(beginning)), language)
        return InstantLists.before.goOn(after: words) || verbs.goOn(after: words)
    }

    /// In this order: "Music" is the app, and "the music folder" the folder. "The music board" is for `ShelfPhrase`.
    var kinds: [Kind] { noun.map { allKinds.contains($0) ? [$0] : [] } ?? allKinds }

    var allKinds: [Kind] {
        switch verb {
        case .any: [.app, .folder, .site, .board]
        case .app: [.app]
        case .page: [.site]
        }
    }

    // MARK: Addresses

    private static func takingOutAddress(of sentence: String, isSpoken: Bool) -> (text: String, link: String?) {
        guard sentence.contains(where: "/:".contains) else { return (sentence, nil) }
        let parts = sentence.split(whereSeparator: \.isWhitespace), links = parts.map { link(in: String($0), isSpoken: isSpoken) }
        guard let index = links.firstIndex(where: { $0 != nil }) else { return (sentence, nil) }
        return ((parts[..<index] + [Substring(addressWord)] + parts[(index + 1)...]).joined(separator: " "), links[index])
    }

    /// As `OpenRequest` allows it. "github.com" alone can also be the name of an app, so that is a word like any other.
    private static func link(in part: String, isSpoken: Bool) -> String? {
        let text = part.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”'‘’,!<>()"))
        guard text.contains(where: "/:".contains) else { return nil }
        // At the end of a path that was typed it can belong to it.
        let address = isSpoken && text.hasSuffix(".") ? String(text.dropLast()) : text
        do {
            switch try OpenRequest.reading(address) {
            case let .link(url): return url.absoluteString
            case let .folder(path): return path
            case .app: return try OpenRequest.site(named: address)?.absoluteString
            }
        } catch { return nil }  // of another kind, so it is for Claude
    }

    static func isPath(_ link: String) -> Bool { link.hasPrefix("~") || link.hasPrefix("/") }

    /// "Example dot com" is how people say it.
    private static func joiningAddress(in object: ArraySlice<String>) -> ArraySlice<String> {
        guard object.count <= longestSpokenAddress, object.contains("dot") else { return object }
        return [object.joined(separator: " ").replacingOccurrences(of: " dot ", with: ".")]
    }

    var mayBecomeAddress: Bool { verb != .app && said.count <= Self.longestSpokenAddress && said.dropFirst().first == "dot" }
}
