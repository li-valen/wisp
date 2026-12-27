import Foundation

public enum GuessOutcome: String, CaseIterable, Sendable {
    case right
    /// The user went on talking, or the last transcript was different.
    case wordsChanged
    /// The words were right, but the picture was out of date, or there was no newer one to tell.
    case screenChanged
    /// The hold was no question after all, or was stopped.
    case abandoned
    /// The connection failed. This says nothing about guessing.
    case failed
    /// The API takes nothing more for now.
    case turnedAway

    var isFailure: Bool { self == .failed || self == .turnedAway }
}

public struct TokenCount: Codable, Equatable, Sendable {
    public static let none = TokenCount(input: 0, output: 0)

    public let input: Int
    public let output: Int

    public init(input: Int, output: Int) {
        self.input = input
        self.output = output
    }

    public static func + (one: TokenCount, other: TokenCount) -> TokenCount {
        TokenCount(input: one.input + other.input, output: one.output + other.output)
    }
}

/// How often guesses were right, what the others cost, and whether to go on guessing. Numbers only, so it can be saved.
public struct GuessRecord: Codable, Equatable, Sendable {
    public static let defaultsKey = "headStartRecord"

    /// So many of the latest holds with a guess count, and with fewer than `fewest` nothing is decided.
    private static let window = 8
    private static let fewest = 6
    private static let shortestRest = 10
    private static let longestRest = 40

    public private(set) var right = 0
    public private(set) var wordsChanged = 0
    public private(set) var screenChanged = 0
    public private(set) var abandoned = 0
    public private(set) var failed = 0
    /// What was paid for guesses nobody saw. Input is what the API counted, if it got to say so. Output is an estimate from the
    /// text that arrived and leaves out what Claude thought without writing, so it is the least it can be.
    public private(set) var wasted = TokenCount.none
    /// So many questions are still asked without guessing.
    public private(set) var rest = 0
    /// How the latest holds with a guess went, oldest first.
    private var recent: [Bool] = []
    /// The next rest. More than the shortest one means that the last one has not paid off yet.
    private var nextRest = Self.shortestRest

    public init() {}

    public var sent: Int { right + wordsChanged + screenChanged + abandoned + failed }
    public var mayGuess: Bool { rest == 0 }
    /// Nil before the first guess that got an answer.
    public var shareRight: Double? {
        let decided = sent - failed
        return decided > 0 ? Double(right) / Double(decided) : nil
    }

    /// Counts one guess.
    public func adding(_ outcome: GuessOutcome, spent: TokenCount) -> GuessRecord {
        var next = self
        switch outcome {
        case .right: next.right += 1
        case .wordsChanged: next.wordsChanged += 1
        case .screenChanged: next.screenChanged += 1
        case .abandoned: next.abandoned += 1
        case .failed: next.failed += 1
        case .turnedAway:
            next.failed += 1
            // The questions themselves need what little the API still takes.
            next.rest = max(rest, Self.shortestRest)
        }
        if outcome != .right { next.wasted = wasted + spent }
        return next
    }

    /// Call it once when a hold is over, with how its guesses went. Two in one hold count as one try, which was right if the
    /// last of them was: otherwise a pause in mid-sentence would count twice.
    public func judging(_ outcomes: [GuessOutcome]) -> GuessRecord {
        guard outcomes.contains(where: { !$0.isFailure }) else { return self }
        return judging(isRight: outcomes.contains(.right))
    }

    /// Call it after each question that was asked without a guess because of a rest.
    public func afterQuestionWithoutGuess() -> GuessRecord {
        var next = self
        next.rest = max(rest - 1, 0)
        return next
    }

    /// After a rest one hold is enough to tell: a right one ends the caution, a wrong one starts a rest twice as long.
    private func judging(isRight: Bool) -> GuessRecord {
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

    // MARK: - Saving

    /// Throws if what is there cannot be read. Start over with an empty record then.
    public static func saved(in defaults: UserDefaults) throws -> GuessRecord {
        guard let data = defaults.data(forKey: defaultsKey) else { return GuessRecord() }
        return try JSONDecoder().decode(GuessRecord.self, from: data)
    }

    public func save(in defaults: UserDefaults) throws {
        defaults.set(try JSONEncoder().encode(self), forKey: Self.defaultsKey)
    }
}

/// Rough token counts, for when the API did not get to say. Only for the counters.
public enum TokenEstimate {
    /// Claude reads pictures in squares with this edge, a token each.
    private static let patch = 28
    private static let charactersPerToken = 3.5

    public static func picture(width: Int, height: Int) -> Int {
        guard width > 0, height > 0 else { return 0 }
        return ((width - 1) / patch + 1) * ((height - 1) / patch + 1)
    }

    public static func text(_ text: String) -> Int {
        Int((Double(text.count) / charactersPerToken).rounded(.up))
    }
}
