/// A check of a proof that is open: what the question at hand wants, and what was named before. It goes on with "next gap", and
/// ends with a question about something else or after a while without a word.
public struct ProofCheck: Equatable, Sendable {
    public static let lifetime: Duration = .seconds(15 * 60)
    /// Enough to know a gap by. Claude also has the answers themselves in the conversation.
    static let longestNamed = 400
    static let mostNamed = 6

    public let request: ProofRequest
    /// What the answers of this check said, oldest first, without hints and explanations.
    public let named: [String]
    /// Whether the person spoke of a proof since it began, and not only of "my work", which can be anything on the screen. Only then
    /// their selected text is read.
    public let isAboutProof: Bool
    /// The process of the app in front, or nil while that is not known.
    private let app: Int32?
    /// False until there is an answer, which can fail to come.
    private let isAnswered: Bool
    private let usedAt: ContinuousClock.Instant

    /// The check that this question belongs to, or nil if it is about something else. `open` is the check until now.
    public static func following(
        _ open: ProofCheck?, question: String, inApp app: Int32? = nil, at now: ContinuousClock.Instant
    ) -> ProofCheck? {
        let open = open.flatMap { $0.usedAt.duration(to: now) <= lifetime ? $0 : nil }
        let isElsewhere = open?.app != nil && app != nil && open?.app != app
        guard let asked = ProofWords.request(in: question, isOpen: open != nil, isElsewhere: isElsewhere) else { return nil }
        let request = open.map { $0.meaning(of: asked) } ?? asked
        return ProofCheck(
            request: request, named: request == .start ? [] : open?.named ?? [],
            isAboutProof: ProofWords.namesProof(question) || asked != .start && open?.isAboutProof == true,
            app: app ?? open?.app, isAnswered: false, usedAt: now
        )
    }

    /// While no gap was named, there is none to go on from. "Try again" after a question that failed asks the same thing once more.
    private func meaning(of asked: ProofRequest) -> ProofRequest {
        guard !named.isEmpty else { return .start }
        return asked == .again && !isAnswered ? request : asked
    }

    /// The check with the answer to its question.
    public func answered(_ words: String, at now: ContinuousClock.Instant) -> ProofCheck {
        let short = words.count > Self.longestNamed ? words.prefix(Self.longestNamed) + "\u{2026}" : words[...]
        let isGap = ![.fix, .why, .show].contains(request)
        return ProofCheck(
            request: request, named: isGap ? (named + [String(short)]).suffix(Self.mostNamed) : named, isAboutProof: isAboutProof, app: app,
            isAnswered: true, usedAt: now
        )
    }
}
