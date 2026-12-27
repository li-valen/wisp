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
    case refused
}

/// What a page can do to an answer: once Claude has read one, a step may come from the page and not from the person.
struct StepRule {
    private let words: String
    private let purpose: QuestionPurpose
    /// What Claude has read.
    var pages: [PageNote]

    init(_ start: PageStart) { (words, purpose, pages) = (start.words, QuestionPurpose(of: start.words), start.given.map { [$0] } ?? []) }

    /// Somebody who only asks wants nothing done.
    func leave(for command: HandCommand) -> StepLeave {
        guard !pages.isEmpty else { return .free }
        if purpose == .answer { return .refused }
        return .free
    }

}
