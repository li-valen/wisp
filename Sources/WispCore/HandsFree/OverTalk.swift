import Foundation

/// Whether somebody talks while Wisp does. What is left of Wisp's own voice in the microphone is never quite gone, and how much that is depends on the loudspeaker,
/// its volume and the room. So it learns that from what it hears, and only what is clearly louder counts.
public struct OverTalk: Equatable, Sendable {
    struct Piece: Equatable {
        let left: Double, played: Double
        /// Against how loud Wisp was. Nil if it was silent.
        let over: Double?
        let isOver: Bool
    }

    /// So much louder than Wisp's own rest, and than the room, in decibels. Each time that nobody was there after all it takes more.
    static let aboveRest = 6.0, aboveRoom = 12.0, learnt = 4.0
    /// So many blocks of 16 ms out of the last ones have to be that loud: a syllable or two, and not a key or a door.
    static let enough = 13, among = 22
    /// Softer than this nothing of what Wisp plays can be told from the room. Its voice is at some -22.
    static let silence = -45.0
    /// Softer than this no room is.
    private static let quietest = -75.0
    /// How long a sound still echoes, and how much it has to have heard of itself first. In blocks.
    private static let echoes = 18, firstLesson = 40
    private static let memory = 400, mostMistakes = 3

    private let pieces: [Piece]
    /// What was left of its own voice, against how loud that was, in its last blocks.
    private let rests: [Double]
    private let mistakes: Int

    public init() { self.init(pieces: [], rests: [], mistakes: 0) }
    private init(pieces: [Piece], rests: [Double], mistakes: Int) { (self.pieces, self.rests, self.mistakes) = (pieces, rests, mistakes) }

    /// - Parameters:
    ///   - left: How loud the microphone is without Wisp's voice, in decibels.
    ///   - played: How loud Wisp is.
    public func hearing(left: Double, played: Double) -> OverTalk {
        let loudest = max(played, pieces.suffix(Self.echoes).map(\.played).max() ?? Self.silence)
        let isPlaying = loudest > Self.silence
        let isKnown = !isPlaying || rests.count >= Self.firstLesson
        let limit = max(room + Self.aboveRoom, isPlaying ? loudest + rest + Self.aboveRest + Self.learnt * Double(mistakes) : room + Self.aboveRoom)
        let piece = Piece(left: left, played: played, over: isPlaying ? left - loudest : nil, isOver: isKnown && left > limit)
        // Whoever talks over it teaches it nothing about itself, or it would soon be deaf to them.
        let rests = isPlaying && !piece.isOver ? Array((rests + [left - loudest]).suffix(Self.memory)) : rests
        return OverTalk(pieces: Array((pieces + [piece]).suffix(Self.memory)), rests: rests, mistakes: mistakes)
    }

    /// How many blocks ago somebody began to talk, or nil if nobody does.
    public var begunAgo: Int? {
        let last = pieces.suffix(Self.among)
        guard last.count(where: \.isOver) >= Self.enough, let first = last.firstIndex(where: \.isOver) else { return nil }
        return pieces.endIndex - first
    }

    /// Nobody has said anything after all, so that was Wisp itself, and it learns from it.
    public var mistaken: OverTalk {
        OverTalk(pieces: silent, rests: Array((rests + pieces.suffix(Self.among).compactMap { $0.isOver ? $0.over : nil }).suffix(Self.memory)), mistakes: min(mistakes + 1, Self.mostMistakes))
    }
    /// It begins to talk anew, and still knows the room.
    public var anew: OverTalk { OverTalk(pieces: silent, rests: rests, mistakes: 0) }
    private var silent: [Piece] { pieces.map { Piece(left: $0.left, played: $0.played, over: $0.over, isOver: false) } }

    private var rest: Double { Self.share(0.97, of: rests) ?? 0 }
    private var room: Double { max(Self.share(0.1, of: pieces.map(\.left)) ?? Self.quietest, Self.quietest) }

    private static func share(_ share: Double, of values: [Double]) -> Double? {
        values.isEmpty ? nil : values.sorted()[min(Int(Double(values.count) * share), values.count - 1)]
    }
}
