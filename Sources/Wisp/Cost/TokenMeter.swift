import os
import WispCore

/// Counts the tokens of one question while its answer arrives, wherever that happens.
///
/// It goes along with `ScreenQuestion` without being a part of what is asked: two questions are the same, whatever they cost. The early
/// question has to be the same as the real one.
final class TokenMeter: Equatable, Sendable {
    private struct State {
        var tally = TokenTally()
        var early: TokenMeter?
        var provider: String?
        var onEnd: (@Sendable () -> Void)?
        var onRetry: (@Sendable () -> Void)?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    var count: TokenCount {
        let (own, early) = state.withLock { ($0.tally.count, $0.early) }
        guard let early else { return own }
        return own.total > 0 ? early.count + own : early.count
    }

    /// Who answers instead of Claude. Nil for Claude.
    var provider: String? {
        let (own, early) = state.withLock { ($0.provider, $0.early) }
        return own ?? early?.provider
    }

    func goes(to provider: String) { state.withLock { $0.provider = provider } }

    /// Whether the answer was begun before the keys went up.
    var isEarly: Bool { state.withLock { $0.early != nil } }

    func hear(_ news: TokenNews) {
        let onEnd = state.withLock { state in
            state.tally = state.tally.hearing(news)
            return state.tally.count.isWhole ? state.onEnd : nil
        }
        onEnd?()
    }

    /// The answer to this question is the one that was begun early for another one just like it.
    func reads(from early: TokenMeter) { state.withLock { $0.early = early } }

    /// Calls this when Claude has said how much it wrote, unless that was before. Held hints still arrive when the first one was told.
    func whenWhole(_ call: @escaping @Sendable () -> Void) {
        let early = state.withLock { state in
            state.onEnd = call
            return state.early
        }
        early?.whenWhole(call)
    }

    /// The question goes out once more, because nothing came of the first time.
    func asksAgain() { state.withLock { $0.onRetry }?() }
    func whenAskedAgain(_ call: @escaping @Sendable () -> Void) { state.withLock { $0.onRetry = call } }

    static func == (_: TokenMeter, _: TokenMeter) -> Bool { true }
}
