/// A check of a proof that is open: what the question at hand wants, and what was named before. It goes on with "next gap", and
/// ends with a question about something else or after a while without a word.
public struct ProofCheck: Equatable, Sendable {
    public static let lifetime: Duration = .seconds(15 * 60)
    /// Enough to know a gap by. Claude also has the answers themselves in the conversation.
    static let longestNamed = 400
    static let mostNamed = 6

    public let request: ProofRequest
    /// What the answers of this check said, oldest first, without the hints.
    public let named: [String]
    private let usedAt: ContinuousClock.Instant

    /// The check that this question belongs to, or nil if it is about something else. `open` is the check until now.
    public static func following(_ open: ProofCheck?, question: String, at now: ContinuousClock.Instant) -> ProofCheck? {
        let open = open.flatMap { $0.usedAt.duration(to: now) <= lifetime ? $0 : nil }
        guard let request = ProofWords.request(in: question, isOpen: open != nil) else { return nil }
        return ProofCheck(request: request, named: request == .start ? [] : open?.named ?? [], usedAt: now)
    }

    /// The check with the answer to its question.
    public func answered(_ words: String, at now: ContinuousClock.Instant) -> ProofCheck {
        guard request != .fix else { return ProofCheck(request: request, named: named, usedAt: now) }
        let short = words.count > Self.longestNamed ? words.prefix(Self.longestNamed) + "\u{2026}" : words[...]
        return ProofCheck(request: request, named: (named + [String(short)]).suffix(Self.mostNamed), usedAt: now)
    }
}
