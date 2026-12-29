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
    private let words: String
    private let purpose: QuestionPurpose
    /// What Claude has read.
    var pages: [PageNote]
    /// Whether the person has said yes to a step since.
    var isAllowed = false

    var looking: LookingStep { LookingStep(words: words, pages: pages) }

    /// Whether they plainly only want to know something. Then nothing risky is done for them, page or not.
    var isOnlyAsked: Bool { purpose == .answer }

    init(_ start: PageStart) { (words, purpose, pages) = (start.words, QuestionPurpose(of: start.words), start.given.map { [$0] } ?? []) }

    /// Somebody who only asks wants nothing done, so Claude may only go on looking. If that is not plain, they are asked before the first step that does more.
    /// And an address that comes neither from them nor from a link can carry away what Claude has seen, so they are asked about each.
    /// - Parameter asks: Whether they can be asked at all. Without that an address with something behind its "?" stays closed.
    func leave(for command: HandCommand, asks: Bool = true) -> StepLeave {
        // A picture alone can fool Claude, too, and it looks into mails and chats by itself.
        guard !pages.isEmpty else { return isOnlyAsked && carriesAway(command) ? .refused : .free }
        if purpose == .answer { return looking.mayBeOne(command) ? .looking : .refused }
        let address = command.address, isKnown = address.map { address in hasSaid(address) || pages.contains { $0.hasLink(to: address) } } ?? true
        guard asks else { return isKnown || address.map(Self.carriesWords) != true ? .free : .strange }
        if purpose == .unclear, !isAllowed, !command.changesNothing { return .doubted }
        return isKnown ? .free : .doubted
    }

    /// Before anything was read: an address that takes something along to a site that nobody knows, or a number of Claude's own that could be a code.
    private func carriesAway(_ command: HandCommand) -> Bool {
        if let address = command.address {
            guard !hasSaid(address) else { return false }
            // Another map of their own choice, with the place that they have named.
            return Self.carriesWords(address) && !looking.isTheirs(Self.behind(address), isAddress: true) || !Self.isKnown(address) && hasNumber(address)
        }
        if case let .type(text, _) = command { return hasNumber(text) }
        return false
    }

    /// Whether it tells something to a site that nobody knows. A search on one that people call by its name is fine, but anybody can make a form on
    /// docs.google.com and read what it gets. And Google leads on to any other site.
    private static func carriesWords(_ address: String) -> Bool {
        let behind = behind(address)
        return !behind.isEmpty && (!isKnown(address) || behind.contains("://"))
    }

    /// What it takes along, with a name in front of the host.
    private static func behind(_ address: String) -> String {
        guard let url = URL(string: address) else { return "" }
        return [url.user, url.password, url.query(percentEncoded: false), url.fragment(percentEncoded: false)].compactMap { $0 }.joined(separator: " ").replacingOccurrences(of: "+", with: " ")
    }

    private static func isKnown(_ address: String) -> Bool { URL(string: address)?.host().map { PageSites.isKnown($0.lowercased()) } ?? false }

    /// Four digits or more that are neither theirs nor a year, also with something between them: "48-15-16".
    private func hasNumber(_ text: String) -> Bool {
        let theirs = Self.digits(in: words)
        return Self.digits(in: text).contains { number in number.count >= 4 && !Self.year.matches(number) && !theirs.contains(number) }
    }

    private static func digits(in text: String) -> [String] {
        numbers.replacing(in: text, with: "$1").split { !$0.isNumber }.map(String.init)
    }

    /// Before the next digit.
    private static let numbers = WordPattern("(\\d)[ .-](?=\\d)")
    private static let year = WordPattern("^(?:19|20)\\d\\d$")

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
