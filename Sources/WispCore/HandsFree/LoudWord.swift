/// Finds a word or two that somebody says louder than everything around, with a moment of less before and behind: "stop!" while a game, music or other people can
/// be heard. In a reading of all of that sound the word would be lost among the others, so it is read by itself. A value: every piece of sound makes a new one.
public struct LoudWord: Equatable, Sendable {
    public typealias Instant = ContinuousClock.Instant

    private struct Piece: Equatable { let decibels: Double, until: Instant }

    /// How much it stands out on both sides, in decibels.
    static let standsOut = 8.0
    /// In pieces of some 100 ms: what comes behind it, a gap inside of it ("Wisp, stop"), its length at most, and how much was heard before it.
    private static let behind = 2, gap = 4, longest = 16, before = 4, looksBack = 10
    private static let piece: Duration = .milliseconds(100)

    private let pieces: [Piece]
    /// Where the last one ended, so that each end is found once.
    private let last: Instant?
    /// From a bit before to a bit behind the word, in the moment that it is over.
    public let found: ClosedRange<Instant>?

    public init() { self.init(pieces: [], last: nil, found: nil) }
    private init(pieces: [Piece], last: Instant?, found: ClosedRange<Instant>?) { (self.pieces, self.last, self.found) = (pieces, last, found) }

    public func hearing(_ decibels: Double, until: Instant) -> LoudWord {
        let pieces = Array((self.pieces + [Piece(decibels: max(decibels, RoomLevel.silence), until: until)]).suffix(Self.longest + Self.behind + Self.looksBack))
        guard let run = Self.run(in: pieces), last.map({ $0 < pieces[run.upperBound].until }) ?? true else { return LoudWord(pieces: pieces, last: last, found: nil) }
        return LoudWord(pieces: pieces, last: pieces[run.upperBound].until, found: pieces[run.lowerBound].until - Self.piece * 3 ... pieces[run.upperBound].until + Self.piece * 2)
    }

    /// The first and the last piece of it.
    private static func run(in pieces: [Piece]) -> ClosedRange<Int>? {
        let levels = pieces.map(\.decibels), end = levels.count - behind - 1
        guard end >= before else { return nil }
        // Everything is held against the word itself, and not against the moment behind it: between two words of somebody else that can be very soft.
        let limit = (levels[max(0, end - 2) ... end].max() ?? 0) - standsOut
        guard levels[end] >= limit, levels.suffix(behind).allSatisfy({ $0 < limit }) else { return nil }
        var start = end, quiet = 0
        for index in stride(from: end, through: 0, by: -1) {
            quiet = levels[index] >= limit ? 0 : quiet + 1
            if quiet == 0 { start = index }
            if quiet > gap { break }
        }
        guard end - start < longest, start >= before else { return nil }
        let around = levels[max(0, start - looksBack) ..< start].sorted()
        // Some of it may be as loud: "Wisp", and then "stop", or a bang in a game.
        return around[around.count * 6 / 10] < limit ? start ... end : nil
    }
}
