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
    /// Only if all it does is to look, see `LookingStep`. That is known once it is aimed.
    case looking
    /// Only if the person says so, or if it only looks.
    case doubted
    case refused
    /// It could carry away what Claude has seen, and the question about that is turned off.
    case strange
}

/// What a page can do to an answer: once Claude has read one, a step may come from the page and not from the person.
struct StepRule {
    private var words: String
    private var purpose: QuestionPurpose
    /// "Check if my package is here": all that they have said so far only asks for a look.
    private var isLook: Bool
    /// What Claude has read.
    var pages: [PageNote]
    /// Whether the person has said yes to a step since.
    var isAllowed = false
    /// Of the page that was in front when they asked: "this place" is what it says there.
    var title = ""

    var looking: LookingStep { LookingStep(words: words, pages: pages, title: title) }

    /// Whether they plainly only want to know something. Then nothing risky is done for them, page or not. Without the question before a risky step nobody can
    /// say no to it, so "check if my package is here" is meant like that as well.
    func isOnlyAsked(asks: Bool) -> Bool { purpose == .answer || !asks && isLook }

    /// Whether a program of Claude's may run, which their own words have asked for. Not if it could come from a page and they only want to know something.
    func mayReflex(asks: Bool) -> Bool { pages.isEmpty || purpose == .deed || purpose == .unclear && (isAllowed || !asks) }

    init(_ start: PageStart) {
        (words, purpose, isLook) = (start.words, QuestionPurpose(of: start.words), SeeingWords.asksToKnow(start.words))
        pages = start.given.map { [$0] } ?? []
    }

    /// They have said more in the middle of it. A question in between takes nothing back of what they want to have done.
    mutating func hears(_ more: String) {
        words += "\n" + more
        let wish = QuestionPurpose(of: more)
        if wish != .answer, purpose != .deed { purpose = wish }
        isLook = isLook && SeeingWords.asksToKnow(more)
    }

    /// Somebody who only asks wants nothing done, so Claude may only go on looking. If that is not plain, they are asked before the first step that does more.
    /// And an address that comes neither from them nor from a link can carry away what Claude has seen, so they are asked about each.
    /// - Parameter asks: Whether they can be asked at all. Without that an address with something behind its "?" stays closed.
    func leave(for command: HandCommand, asks: Bool = true) -> StepLeave {
        // A picture alone can fool Claude, too, and it looks into mails and chats by itself.
        guard !pages.isEmpty else {
            guard isOnlyAsked(asks: asks) else { return .free }
            return carriesAway(command) ? .refused : LookingStep.mayDoSomething(command) ? .looking : .free
        }
        if isOnlyAsked(asks: asks) { return looking.mayBeOne(command) ? .looking : .refused }
        let address = command.address, isKnown = address.map { address in hasSaid(address) && !Self.leadsOn(address) || pages.contains { $0.hasLink(to: address) } } ?? true
        guard asks else { return isKnown || address.map(Self.carriesWords) != true ? .free : .strange }
        if purpose == .unclear, !isAllowed, !command.changesNothing { return .doubted }
        return isKnown ? .free : .doubted
    }

    /// Before anything was read: an address that takes something along to a site that nobody knows, or a number of Claude's own that could be a code.
    private func carriesAway(_ command: HandCommand) -> Bool {
        if let address = command.address {
            if Self.leadsOn(address) { return true }
            guard !hasSaid(address) else { return false }
            // Another map of their own choice, with the place that they have named.
            return Self.carriesWords(address) && !looking.isTheirs(Self.behind(address), isAddress: true) || !Self.isKnown(address) && CodeWords.isIn(address, besides: words)
        }
        if case let .type(text, _) = command { return CodeWords.isIn(text, besides: words) }
        return false
    }

    /// Whether it tells something to a site that nobody knows. A search on one that people call by its name is fine.
    private static func carriesWords(_ address: String) -> Bool { leadsOn(address) || !behind(address).isEmpty && !isKnown(address) }

    /// Whether what it takes along ends up with somebody else, whoever's site it is on: Google and its translator go on to any other one, and anybody can make a form
    /// there and read what it gets. Naming Google is no wish for that.
    private static func leadsOn(_ address: String) -> Bool {
        guard let url = URL(string: address), let host = url.host()?.lowercased() else { return false }
        let path = url.path(percentEncoded: false), behind = [url.query(percentEncoded: false), url.fragment(percentEncoded: false)].compactMap { $0 }.joined(separator: "&")
        if host == "docs.google.com", path.hasPrefix("/forms/"), !behind.isEmpty { return true }
        return behind.contains("://") || another.matches(behind) || host.contains("google.") && another.matches(path)
    }

    /// "u=evil.example/481516"
    private static let another = WordPattern("(?i)(?:^|[=/&])(?:[a-z0-9-]+\\.)+[a-z]{2,}/")

    /// What it takes along, with a name in front of the host.
    private static func behind(_ address: String) -> String {
        guard let url = URL(string: address) else { return "" }
        return [url.user, url.password, url.query(percentEncoded: false), url.fragment(percentEncoded: false)].compactMap { $0 }.joined(separator: " ").replacingOccurrences(of: "+", with: " ")
    }

    private static func isKnown(_ address: String) -> Bool { URL(string: address)?.host().map { PageSites.isKnown($0.lowercased()) } ?? false }

    private func hasSaid(_ address: String) -> Bool { URL(string: address)?.host().map { PageSites.isNamed($0.lowercased(), in: words) } ?? false }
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
