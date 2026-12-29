import Foundation
import WispCore

/// What a question has to do with web pages at the moment when it goes out.
public struct PageStart: Sendable {
    /// The person's own words, without anything that Wisp puts in front of them.
    public let words: String
    /// The page that goes along with them.
    public let given: PageNote?
    /// The pages that were in front when they asked, for when the app in front now has none. What they mean the most comes first.
    public let owners: @MainActor @Sendable () async -> [PageOwner]

    public init(_ words: String = "", given: PageNote? = nil, owners: @escaping @MainActor @Sendable () async -> [PageOwner] = { [] }) {
        (self.words, self.given, self.owners) = (words, given, owners)
    }
}

/// Whether a step may still be done, now that Claude may have read what others wrote.
enum StepLeave: Equatable {
    case free
    /// Only if the person says so.
    case doubted
    case refused
    /// It could carry away what Claude has seen, and the question about that is turned off.
    case strange
}

/// What a page can do to an answer: once Claude has read one, a step may come from the page and not from the person.
struct StepRule {
    private var words: String
    private var purpose: QuestionPurpose
    /// What Claude has read.
    var pages: [PageNote]
    /// Whether the person has said yes to a step since.
    var isAllowed = false

    /// Whether they plainly only want to know something. Then nothing risky is done for them, page or not.
    var isOnlyAsked: Bool { purpose == .answer }

    init(_ start: PageStart) { (words, purpose, pages) = (start.words, QuestionPurpose(of: start.words), start.given.map { [$0] } ?? []) }

    /// They have said more in the middle of it. A question in between takes nothing back of what they want to have done.
    mutating func hears(_ more: String) {
        words += "\n" + more
        let wish = QuestionPurpose(of: more)
        if wish != .answer, purpose != .deed { purpose = wish }
    }

    /// Somebody who only asks wants nothing done. If that is not plain, they are asked before the first step. And an address that comes neither
    /// from them nor from a link can carry away what Claude has seen, so they are asked about each.
    /// - Parameter asks: Whether they can be asked at all. Without that an address with something behind its "?" stays closed.
    func leave(for command: HandCommand, asks: Bool = true) -> StepLeave {
        guard !pages.isEmpty else { return .free }
        if purpose == .answer { return .refused }
        let address = command.address, isKnown = address.map { address in hasSaid(address) || pages.contains { $0.hasLink(to: address) } } ?? true
        guard asks else { return isKnown || address.map(Self.carriesWords) != true ? .free : .strange }
        if purpose == .unclear, !isAllowed, !command.changesNothing { return .doubted }
        return isKnown ? .free : .doubted
    }

    /// Whether it tells something to a site that nobody knows. A search on one that people call by its name is fine, but anybody can make a form on
    /// docs.google.com and read what it gets.
    private static func carriesWords(_ address: String) -> Bool {
        guard let url = URL(string: address), let host = url.host()?.lowercased(), url.query()?.isEmpty == false else { return false }
        return host == "docs.google.com" || !KnownSites.all.contains { URL(string: $0.address)?.host().map { isSame(host, as: $0) } ?? false }
    }

    /// Whether they have named the site, as in "go to wikipedia.org" and "look it up on Wikipedia". That counts for its languages and its mobile pages as well,
    /// but for no other part of it: whoever says "Google" has not asked for a form on docs.google.com, which anybody can read who has made it.
    private func hasSaid(_ address: String) -> Bool {
        guard let host = URL(string: address)?.host()?.lowercased() else { return false }
        let named = words.lowercased().split { !$0.isLetter && !$0.isNumber && !".-".contains($0) }.map { $0.trimmingCharacters(in: ["."]) }
        return (named + KnownSites.hosts(namedIn: words)).contains { Self.isSame(host, as: $0) }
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

extension HandCommand {
    fileprivate var changesNothing: Bool {
        switch self {
        case .wait, .scroll: return true
        default: return false
        }
    }

    /// The web or mail address that it leads to. Typing one is as good as opening it, because it may go to where a browser has its address.
    var address: String? {
        let text: String
        switch self {
        case let .open(name): text = name
        case let .type(typed, _): text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        default: return nil
        }
        if ["http:", "https:", "mailto:"].contains(where: text.lowercased().hasPrefix) { return text }
        return text.range(of: Self.bareAddress, options: .regularExpression) == nil ? nil : "https://" + text
    }

    /// "evil.example/?d=1", which a browser opens as well. "Milk" and "3.14" are none.
    private static let bareAddress = #"^(?:(?:[\w-]+\.)+\p{L}{2,}|(?:\d+\.){3}\d+)(?::\d+)?(?:$|[/?#\s])"#
}
