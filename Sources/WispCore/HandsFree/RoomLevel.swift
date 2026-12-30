/// How loud a room is while nobody talks, and what stands out of it. It learns all the time that the microphone is open, so it fits a silent bedroom as well as a
/// loud café. A value: every piece of sound makes a new one.
public struct RoomLevel: Equatable, Sendable {
    public typealias Instant = ContinuousClock.Instant

    private struct Piece: Equatable {
        let decibels: Double, until: Instant, length: Duration
        /// How loud the room was, as that was known by then.
        let floor: Double
    }

    /// What stood out since a moment.
    public struct Voice: Equatable, Sendable {
        /// How long, without the gaps.
        public let length: Duration
        /// How much it went up and down, in decibels. A voice does that with every syllable, and a hum does not.
        public let swing: Double
        /// How much louder than the room it was, in the mean. Somebody at the Mac is far above it, and the next room or a film is not.
        public let above: Double

        public init(length: Duration, swing: Double, above: Double = 20) { (self.length, self.swing, self.above) = (length, swing, above) }
        public static let none = Voice(length: .zero, swing: 0, above: 0)
    }

    /// Less than this above the room is the room. Six decibels are twice the sound, and softly spoken words have ten and more.
    static let clearly = 6.0
    /// The room is as loud as the softest tenth of so many pieces, which are some ten seconds. Nobody talks for that long without taking a breath.
    private static let known = 100, softest = 10
    /// Nothing that is told to Wisp takes longer.
    private static let memory: Duration = .seconds(60)
    /// Below this, a microphone only hears itself.
    static let silence = -75.0
    private static let longestPiece: Duration = .milliseconds(200)

    private let pieces: [Piece]

    public init() { self.init(pieces: []) }
    private init(pieces: [Piece]) { self.pieces = pieces }

    public func hearing(_ decibels: Double, until: Instant) -> RoomLevel {
        let decibels = max(decibels, Self.silence), before = pieces.filter { $0.until.duration(to: until) <= Self.memory }
        let length = min(before.last.map { $0.until.duration(to: until) } ?? Self.longestPiece / 2, Self.longestPiece)
        let floor = Self.floor(of: before.suffix(Self.known - 1).map(\.decibels) + [decibels])
        return RoomLevel(pieces: before + [Piece(decibels: decibels, until: until, length: length, floor: floor)])
    }

    public func voice(since start: Instant) -> Voice {
        let loud = standingOut.filter { $0.until >= start }
        guard !loud.isEmpty else { return .none }
        let mean = loud.map(\.decibels).reduce(0, +) / Double(loud.count)
        let swing = (loud.map { ($0.decibels - mean) * ($0.decibels - mean) }.reduce(0, +) / Double(loud.count)).squareRoot()
        let now = Self.floor(of: pieces.suffix(Self.known).map(\.decibels)), above = loud.map { $0.decibels - min($0.floor, now) }.reduce(0, +) / Double(loud.count)
        return Voice(length: loud.map(\.length).reduce(.zero, +), swing: swing, above: above)
    }

    /// Whether something has stood out just now.
    public func isLoud(at now: Instant, within time: Duration) -> Bool { standingOut.contains { $0.until.duration(to: now) <= time } }

    /// Whoever begins to talk before the room was heard is only told from it by the first pause. So what is known now counts as well.
    private var standingOut: [Piece] {
        let now = Self.floor(of: pieces.suffix(Self.known).map(\.decibels))
        return pieces.filter { $0.decibels - min($0.floor, now) >= Self.clearly }
    }

    private static func floor(of levels: [Double]) -> Double { levels.isEmpty ? silence : levels.sorted()[levels.count / softest] }
}
