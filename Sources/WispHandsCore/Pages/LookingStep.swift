import Foundation
import WispCore

/// Which steps only look: scrolling, going back, a link or a tab that shows something else, an address, a search. They go on for somebody who only asks, also
/// once Claude has read what others wrote.
///
/// So a page that has fooled Claude must gain nothing by one. An address and a text can carry away what Claude has seen, so they are either from the page
/// itself or made of the person's own words. And a link can do something as soon as somebody follows it: one that says so, in its name or address, is no look.
struct LookingStep {
    /// The person's own words.
    let words: String
    /// What Claude has read.
    let pages: [PageNote]

    /// Whether it could be one, as far as that is known before anybody has looked at what it is aimed at.
    func mayBeOne(_ command: HandCommand) -> Bool {
        switch command {
        case .wait, .scroll, .done, .click(_, .single), .type: return true
        case let .key(chord, _): return chord.onlyLooks || chord == Self.enter
        case .open: return command.address.map(isKnown) ?? false
        case .click, .drag, .menu, .focus: return false
        }
    }

    func isOne(_ command: HandCommand, in context: ActionContext) -> Bool {
        guard mayBeOne(command) else { return false }
        switch command {
        case .click: return showsSomethingElse(context)
        case let .type(text, _): return Self.isSearch(context) && (command.address.map(isKnown) ?? isTheirs(text))
        case let .key(chord, _): return chord.onlyLooks || Self.isSearch(context)
        case .wait, .scroll, .done, .open, .drag, .menu, .focus: return true
        }
    }

    private static let enter = KeyChord(.named(.enter))

    // MARK: - Links, tabs and fields

    /// The ways of a map are radio buttons on many pages. In a form with their details one can be an answer.
    private func showsSomethingElse(_ context: ActionContext) -> Bool {
        let name = RiskText(context.name)
        guard !name.isBlank, name.firstWord.map(Self.deeds.contains) != true else { return false }
        switch context.kind {
        case .tab: return true
        case .radio: return !context.hasPersonalDetails && context.dialog.isEmpty
        case .link: return !pages.flatMap { $0.addresses(ofLink: context.name) }.contains(where: Self.doesSomething)
        default: return false
        }
    }

    private static func isSearch(_ context: ActionContext) -> Bool {
        guard context.kind == .search || context.kind == .field else { return false }
        return RiskJudge.isSearch(context) || RiskText(context.name).firstWord == "filter"
    }

    // MARK: - Addresses

    /// Whether it is on a page that was read, or says nothing but what they have said themselves, on a site that they have named or that everybody knows.
    private func isKnown(_ address: String) -> Bool {
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return false }
        if pages.contains(where: { $0.hasLink(to: address) }) { return !Self.doesSomething(address) }
        guard let host = url.host()?.lowercased(), url.user == nil, url.port == nil, PageSites.isKnown(host) || PageSites.isNamed(host, in: words) else { return false }
        let rest = [url.path(percentEncoded: false), url.query(percentEncoded: false), url.fragment(percentEncoded: false)]
        return isTheirs(rest.compactMap { $0 }.joined(separator: " ").replacingOccurrences(of: "+", with: " "), isAddress: true)
    }

    /// Whether following it changes something, or puts a program on the Mac.
    private static func doesSomething(_ address: String) -> Bool {
        let rest = address.range(of: "://").map { String(address[$0.upperBound...].drop { $0 != "/" }) } ?? address
        let path = rest.prefix { $0 != "?" && $0 != "#" }.lowercased()
        return programs.contains(where: path.hasSuffix) || !doing.isDisjoint(with: RiskText(rest).words)
    }

    // MARK: - Their own words

    /// Whether every word of it is one of theirs, or one that any search has. Signs that nobody sees could carry something as well.
    private func isTheirs(_ text: String, isAddress: Bool = false) -> Bool {
        let theirs = RiskText(words).words, said = RiskText(text).words
        guard text.count <= Self.longest, isAddress || !said.isEmpty, text.allSatisfy({ $0.isLetter || $0.isNumber || " \n.,:;?!'\"&/()-_=#".contains($0) }) else { return false }
        return said.allSatisfy { word in Self.usual.contains(word) || theirs.contains { Self.isSame(word, $0) } }
    }

    /// "Library" and "libraries" are the same one.
    private static func isSame(_ word: String, _ other: String) -> Bool {
        guard word != other else { return true }
        let longer = max(word.count, other.count)
        return word.allSatisfy(\.isLetter) && word.commonPrefix(with: other).count >= max(4, longer - 3)
    }

    private static let longest = 200
    private static let programs = [".dmg", ".pkg", ".zip", ".app", ".iso", ".command", ".sh", ".exe", ".msi", ".mobileconfig"]

    private static func list(_ words: String) -> Set<String> { Set(words.split(whereSeparator: \.isWhitespace).map(String.init)) }

    /// At the beginning of a name they say what it does.
    private static let deeds = doing.union(list("""
    order post publish share reply report agree decline reject like follow join register sign log login book reserve upload download create edit update reset block
    invite run allow enable disable start apply connect open save print export
    """))
    /// In an address, where "order" sorts a list and "post" is a page of a diary.
    private static let doing = list("""
    pay buy checkout cart basket purchase subscribe unsubscribe donate send submit delete remove cancel confirm accept approve vote upvote logout signout renew transfer
    add addtocart install authorize oauth redeem claim activate
    """)
    /// What addresses and searches are made of. None of it says anything about anybody.
    private static let usual = list("""
    search maps map dir api 1 destination origin travelmode driving walking bicycling transit daddr saddr dirflg query q k s wiki w title en travel finance quote
    weather forecast news score result results price prices cost review reviews opening hours open close closing time times schedule route directions way near nearby
    me my now today tonight tomorrow yesterday week weekend next latest current new best cheap cheapest status flight flights train bus address phone number
    the a an of in on at to from for and or is are how what when where who which
    """)
}

/// Whose site an address is on.
enum PageSites {
    /// Everybody knows them, and nobody else can read what is searched for there. On docs.google.com anybody can make a form.
    static func isKnown(_ host: String) -> Bool {
        host != "docs.google.com" && (KnownSites.all.compactMap { URL(string: $0.address)?.host() } + others).contains { isSame(host, as: $0) }
    }

    private static let others = ["maps.apple.com", "duckduckgo.com", "bing.com"]

    /// Whether they have named the site, as in "go to wikipedia.org" and "look it up on Wikipedia". That counts for its languages and its mobile pages as well,
    /// but for no other part of it: whoever says "Google" has not asked for a form on docs.google.com, which anybody can read who has made it.
    static func isNamed(_ host: String, in words: String) -> Bool {
        let named = words.lowercased().split { !$0.isLetter && !$0.isNumber && !".-".contains($0) }.map { $0.trimmingCharacters(in: ["."]) }
        return (named + KnownSites.hosts(namedIn: words)).contains { isSame(host, as: $0) }
    }

    private static func isSame(_ host: String, as named: String) -> Bool {
        let named = named.hasPrefix("www.") ? String(named.dropFirst(4)) : named
        guard named.contains("."), host.hasSuffix(named) else { return false }
        let front = host.dropLast(named.count)
        return front.isEmpty || languages.matches(String(front))
    }

    /// "en.", "zh-yue.", "simple.", "www." and "m.".
    private static let languages = WordPattern("^(?:www|m|simple|[a-z]{2}|[a-z]{2}-[a-z]{2,4})\\.$|^(?:[a-z]{2}|simple)\\.m\\.$")
}

private extension KeyChord {
    /// Back to the page before, and a page up or down.
    var onlyLooks: Bool {
        switch key {
        case .character("["): return modifiers == .command
        case .named(.pageUp), .named(.pageDown): return modifiers.isEmpty
        default: return false
        }
    }
}

private extension PageNote {
    /// Where the links of this name lead, as they are written.
    func addresses(ofLink name: String) -> [String] {
        text.components(separatedBy: "[\(name)](").dropFirst().map { String($0.prefix { $0 != ")" && !$0.isNewline }) }
    }
}
