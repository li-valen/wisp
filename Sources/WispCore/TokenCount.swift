/// The tokens of an answer, as Claude counts them. Never an estimate.
public struct TokenCount: Equatable, Sendable {
    /// Read for the full price.
    public let fresh: Int
    /// Read, and kept by Anthropic for the next questions.
    public let stored: Int
    /// Read from what was kept before.
    public let kept: Int
    public let written: Int
    /// Claude says only at the very end how much it wrote. Until then `written` is a part of it.
    public let isWhole: Bool

    public var read: Int { fresh + stored + kept }
    public var total: Int { read + written }

    public init(fresh: Int = 0, stored: Int = 0, kept: Int = 0, written: Int = 0, isWhole: Bool = false) {
        (self.fresh, self.stored, self.kept, self.written, self.isWhole) = (fresh, stored, kept, written, isWhole)
    }

    /// Complete only if both are.
    public static func + (one: TokenCount, other: TokenCount) -> TokenCount {
        TokenCount(
            fresh: one.fresh + other.fresh, stored: one.stored + other.stored, kept: one.kept + other.kept,
            written: one.written + other.written, isWhole: one.isWhole && other.isWhole
        )
    }
}

/// What one event of a stream says about tokens. Its counts are of the whole answer so far, and it may leave some out.
public struct TokenNews: Equatable, Sendable {
    private enum Moment { case start, end }

    /// No answer has more, and adding them up can never overflow.
    private static let possible = 0...1_000_000_000
    private let moment: Moment
    private let fresh, stored, kept, written: Int?

    /// - Parameter event: A `message_start` or a `message_delta`. Nil for any other, and for one without counts.
    init?(_ event: [String: Any]) {
        let usage: Any?
        switch event["type"] as? String {
        case "message_start": (moment, usage) = (.start, (event["message"] as? [String: Any])?["usage"])
        case "message_delta": (moment, usage) = (.end, event["usage"])
        default: return nil
        }
        guard let usage = usage as? [String: Any] else { return nil }
        func count(_ name: String) -> Int? { (usage[name] as? Int).flatMap { Self.possible.contains($0) ? $0 : nil } }
        (fresh, stored) = (count("input_tokens"), count("cache_creation_input_tokens"))
        (kept, written) = (count("cache_read_input_tokens"), count("output_tokens"))
    }

    var startsOver: Bool { moment == .start }

    func updating(_ count: TokenCount) -> TokenCount {
        TokenCount(
            fresh: fresh ?? count.fresh, stored: stored ?? count.stored, kept: kept ?? count.kept, written: written ?? count.written,
            isWhole: moment == .end && written != nil
        )
    }
}

/// Counts along while an answer arrives.
public struct TokenTally: Equatable, Sendable {
    /// Of attempts that were given up: Claude Code asks again by itself after a lost connection, and both were paid for.
    private let earlier: TokenCount
    private let current: TokenCount

    public init() { self.init(earlier: TokenCount(isWhole: true), current: TokenCount()) }

    private init(earlier: TokenCount, current: TokenCount) { (self.earlier, self.current) = (earlier, current) }

    public var count: TokenCount { earlier + current }

    public func hearing(_ news: TokenNews) -> TokenTally {
        guard news.startsOver else { return TokenTally(earlier: earlier, current: news.updating(current)) }
        // What the attempt before was still going to say about itself never comes.
        let before = earlier + current
        return TokenTally(
            earlier: TokenCount(fresh: before.fresh, stored: before.stored, kept: before.kept, written: before.written, isWhole: true),
            current: news.updating(TokenCount())
        )
    }
}
