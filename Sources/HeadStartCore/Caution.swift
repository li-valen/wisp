/// Whether to go on with something that is often in vain: after too many misses it rests, and longer if the first try after that misses, too.
struct Caution: Codable, Equatable, Sendable {
    /// So many of the latest tries count, and with fewer than `fewest` nothing is decided.
    private static let window = 8
    private static let fewest = 6
    static let shortestRest = 10
    private static let longestRest = 40

    /// So many questions are still asked without it.
    var rest = 0
    /// How the latest tries went, oldest first.
    var recent: [Bool] = []
    /// More than the shortest one means that the last rest has not paid off yet.
    var nextRest = Self.shortestRest

    func resting() -> Caution {
        var next = self
        next.rest = max(rest, Self.shortestRest)
        return next
    }

    func afterQuestionWithoutGuess() -> Caution {
        var next = self
        next.rest = max(rest - 1, 0)
        return next
    }

    /// After a rest one try is enough to tell: a right one ends the caution, a wrong one starts a rest twice as long.
    func judging(isRight: Bool) -> Caution {
        var next = self
        let isTrial = nextRest > Self.shortestRest
        next.recent = Array((isTrial && isRight ? [] : recent + [isRight]).suffix(Self.window))
        if isTrial && isRight { (next.rest, next.nextRest) = (0, Self.shortestRest) }
        let misses = next.recent.filter { !$0 }.count
        let isMostlyWrong = next.recent.count >= Self.fewest && misses * 2 > next.recent.count
        guard !isRight, isTrial || isMostlyWrong else { return next }
        next.recent = []
        next.rest = nextRest
        next.nextRest = min(nextRest * 2, Self.longestRest)
        return next
    }
}
