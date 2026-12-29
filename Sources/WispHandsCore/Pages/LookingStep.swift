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
    /// Of the page that they had in front.
    var title = ""

    /// Whether it can be more than a look also before anything was read: a picture can fool Claude, and "price is shown in your cart" did.
    static func mayDoSomething(_ command: HandCommand) -> Bool {
        switch command {
        case .click: return true
        case let .key(chord, _): return chord.deletes
        default: return false
        }
    }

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
        if pages.isEmpty, Self.mayDoSomething(command) { return isHarmless(command, in: context) }
        guard mayBeOne(command) else { return false }
        switch command {
        case .click: return showsSomethingElse(context)
        case let .type(text, _): return Self.isSearch(context) && Self.isOneLine(text) && (command.address.map(isKnown) ?? isTheirs(text))
        // After the first Return something else can have the focus. And in an editor cmd+[ moves the text.
        case .key(Self.enter, let times): return times == 1 && Self.isSearch(context)
        case .key(KeyChord(.character("["), .command), _): return RiskJudge.isBrowser(context) && !RiskJudge.isWebEditor(context) && context.kind != .area
        case let .key(chord, _): return chord.onlyLooks
        case .wait, .scroll, .done, .open, .drag, .menu, .focus: return true
        }
    }

    private static let enter = KeyChord(.named(.enter))

    /// Nothing was read: whatever does not say that it does something may be clicked, such as a row, "Next" or a day in a calendar.
    private func isHarmless(_ command: HandCommand, in context: ActionContext) -> Bool {
        if case .key = command { return [.search, .field, .combo].contains(context.kind) }
        let name = RiskText(context.name)
        // Most pages ask about cookies first.
        if name.isAny(of: Self.noCookies), RiskJudge.isBrowser(context), !RiskJudge.isWebEditor(context) { return true }
        let does = Self.saysThatItDoes(name) || context.kind != .link && name.firstWord.map(Self.presses.contains) ?? false
        return !does && !(context.address.map(ActingLink.acts) ?? false)
    }

    // MARK: - Links, tabs and fields

    /// The ways of a map are radio buttons on many pages. Any other one can be an answer, a vote or a setting, and counts at once on some.
    private func showsSomethingElse(_ context: ActionContext) -> Bool {
        let name = RiskText(context.name)
        guard !name.isBlank, !Self.saysThatItDoes(name) else { return false }
        switch context.kind {
        case .tab: return true
        case .radio:
            // "Driving 34 min", as a map writes it.
            let ways = name.words.filter { !Self.lengths.contains($0) && !$0.allSatisfy(\.isNumber) }
            return !ways.isEmpty && ways.allSatisfy(Self.ways.contains)
        case .link: return !(pages.flatMap { $0.addresses(ofLink: context.name) } + [context.address].compactMap { $0 }).contains(where: ActingLink.acts)
        default: return false
        }
    }

    /// "Click here to unsubscribe" does, "How to unsubscribe" is a text about it, and so is a headline.
    private static func saysThatItDoes(_ name: RiskText) -> Bool {
        guard let first = name.firstWord, !asking.contains(first) else { return false }
        return deeds.contains(first) || name.isAny(of: RiskWords.goAhead) || name.isAny(of: answers) || name.begins(with: agreeing) || name.begins(with: turning)
            || name.count <= longestOrder && (!orders.isDisjoint(with: name.words) || name.hasPhrase(of: ActingLink.leaving) || name.hasPhrase(of: Self.consenting))
    }

    private static func isOneLine(_ text: String) -> Bool { !text.dropLast().contains(where: \.isNewline) }

    private static func isSearch(_ context: ActionContext) -> Bool {
        guard context.kind == .search || context.kind == .field else { return false }
        return RiskJudge.isSearch(context) || RiskText(context.name).firstWord == "filter"
    }

    // MARK: - Addresses

    /// Whether it is on a page that was read, or says nothing but what they have said themselves, on a site that they have named or that everybody knows.
    private func isKnown(_ address: String) -> Bool {
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return false }
        if pages.contains(where: { $0.hasLink(to: address) }) { return !ActingLink.acts(address) }
        guard let host = url.host()?.lowercased(), url.user == nil, url.port == nil, PageSites.isKnown(host) || PageSites.isNamed(host, in: words) else { return false }
        let rest = [url.path(percentEncoded: false), url.query(percentEncoded: false), url.fragment(percentEncoded: false)]
        return isTheirs(rest.compactMap { $0 }.joined(separator: " ").replacingOccurrences(of: "+", with: " "), isAddress: true)
    }

    // MARK: - Their own words

    /// Whether every word of it is one of theirs, or one that any search has. Signs that nobody sees could carry something as well.
    func isTheirs(_ text: String, isAddress: Bool = false) -> Bool {
        let theirs = RiskText(words).words, all = RiskText(text).words, said = withoutPlace(all)
        guard text.count <= Self.longest, isAddress || !all.isEmpty, text.allSatisfy({ $0.isLetter || $0.isNumber || " \n.,:;?!'\"&/()-_=#".contains($0) }) else { return false }
        let more = said.filter { word in !theirs.contains { Self.isSame(word, $0) } }
        guard more.allSatisfy({ Self.usual.contains($0) || isAddress && Self.numbers.contains($0) }) else { return false }
        // How often a word comes, and which ones of a hundred, can say something as well.
        return isAddress || more.count <= Self.mostUsual && said.allSatisfy { word in
            said.filter { $0 == word }.count <= max(1, theirs.filter { $0 == word }.count)
        }
    }

    /// Without the name of what they had in front: "does this place have a gym?" is searched for with that. Only one run of words, as they stand in the title, or a
    /// page could spell something with them.
    private func withoutPlace(_ said: [String]) -> [String] {
        let there = RiskText(title).words
        let runs = said.indices.flatMap { start in
            there.indices.map { first in start..<(start + zip(said[start...], there[first...]).prefix { $0 == $1 && !CodeWords.isOne($0) }.count) }
        }
        guard let longest = runs.max(by: { $0.count < $1.count }), !longest.isEmpty else { return said }
        return Array(said[..<longest.lowerBound] + said[longest.upperBound...])
    }

    /// "Library" and "libraries" are the same one. Only these endings: three letters of their own choice for each word could spell out a code.
    private static func isSame(_ word: String, _ other: String) -> Bool {
        guard word != other else { return true }
        let (short, long) = word.count < other.count ? (word, other) : (other, word)
        guard short.count >= 3, long.allSatisfy(\.isLetter) else { return false }
        return ["s", "es", "ed", "ing"].contains { short + $0 == long } || short.last == "y" && short.dropLast() + "ies" == long
            || short.last == "e" && ["ing", "ed"].contains { short.dropLast() + $0 == long }
    }

    private static let longest = 200
    /// Of the name of a link that says what it does. A longer one is a headline.
    private static let longestOrder = 5
    private static let asking = list("how what when where why who which can could do does is are should")
    private static let ways = list("best travel mode modes driving drive walking walk bicycling cycling bike transit flights flight train bus car")
    private static let lengths = list("min mins minute minutes h hr hrs hour hours d day days m km mi mile miles ft")
    private static let answers = ["no", "maybe"].map { RiskText($0) }
    private static let consenting = ["it was me", "count me in", "let them in", "let him in", "let her in", "give access", "close account", "release funds", "check in now"].map { RiskText($0) }
    private static let turning = ["turn off", "turn on", "hand in"].map { RiskText($0) }
    private static let noCookies = ["reject all", "decline all", "reject all cookies", "decline cookies", "reject cookies", "only necessary", "necessary only", "reject optional cookies", "decline optional cookies"].map { RiskText($0) }
    private static let agreeing = ["yes", "i accept", "i agree", "i confirm"].map { RiskText($0) }
    private static let orders = list("""
    cancel unsubscribe subscribe delete remove accept agree confirm approve logout signout deactivate withdraw revoke checkout purchase donate enroll reorder rsvp
    loschen abbestellen abmelden kundigen stornieren supprimer desabonner annuler eliminar cancelar 删除 退订 退出 注销 取消
    """)

    private static func list(_ words: String) -> Set<String> { Set(words.split(whereSeparator: \.isWhitespace).map(String.init)) }

    /// At the beginning of a name they say what it does.
    private static let deeds = ActingLink.doing.union(list("""
    order post publish share reply report agree decline reject like follow join register sign log login book reserve upload download create edit update reset block
    invite run allow enable disable start apply connect open save print export enroll drop deactivate withdraw revoke verify upgrade reactivate restart call dial rsvp request grant merge
    """))
    /// As the name of a button. As that of a link it is a place.
    private static let presses = list("archive trust")
    /// So many of these may stand beside their own words in a search.
    private static let mostUsual = 2
    private static let numbers: Set = ["1"]
    /// What addresses and searches are made of. None of it says anything about anybody.
    private static let usual = list("""
    search maps map dir api destination origin travelmode driving walking bicycling transit daddr saddr dirflg query q k s wiki w title en travel finance quote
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

    private static let others = [
        "maps.apple.com", "duckduckgo.com", "bing.com", "openstreetmap.org", "weather.com", "yr.no", "booking.com", "expedia.com", "kayak.com", "skyscanner.com", "tripadvisor.com",
        "opentable.com", "yelp.com", "imdb.com", "ebay.com", "amazon.co.uk", "amazon.de", "amazon.fr", "amazon.ca", "ups.com", "fedex.com", "usps.com", "dhl.com",
    ]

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
    var deletes: Bool { key == .named(.delete) || key == .named(.forwardDelete) }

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
