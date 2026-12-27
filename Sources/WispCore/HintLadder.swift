/// The help that is written but not told yet, one rung at a time. The first rung is told as it arrives and is never in here.
///
/// It exists only in memory, and nothing prints its rungs: a description of it says how many there are.
public struct HintLadder: Equatable, Sendable {
    /// The first one included. What Claude writes beyond that belongs to the last.
    public static let mostRungs = 4

    private enum End: Equatable { case arriving, whole, cut }

    /// Whole rungs that wait, the next one first.
    private let waiting: [String]
    /// The rung that is still arriving.
    private let half: String
    private let end: End
    /// How many rungs were told.
    public let heard: Int

    /// The rungs that can be told now.
    public var left: Int { waiting.count }
    /// More rungs may come.
    public var isArriving: Bool { end == .arriving }
    /// The answer was cut off, so its end is missing.
    public var isCut: Bool { end == .cut }
    /// Whether there is more than the person got to hear.
    public var hasUnheard: Bool { left > 0 || end != .whole }

    /// The first rung is over, and the next one arrives.
    public init() {
        self.init(waiting: [], half: "", end: .arriving, heard: 1)
    }

    private init(waiting: [String], half: String, end: End, heard: Int) {
        self.waiting = waiting
        self.half = half
        self.end = end
        self.heard = heard
    }

    // MARK: - While the answer arrives

    public func adding(_ text: String) -> HintLadder {
        HintLadder(waiting: waiting, half: half + text, end: end, heard: heard)
    }

    /// Another `@hold` came.
    public func endingRung() -> HintLadder {
        heard + left + 1 < Self.mostRungs ? closingRung(end) : self
    }

    /// The answer is complete.
    public func arrived() -> HintLadder { closingRung(.whole) }

    /// The answer was cut off. Whole rungs stay, and half a rung is worth nothing. Does nothing once it is complete.
    public func cut() -> HintLadder {
        isArriving ? HintLadder(waiting: waiting, half: "", end: .cut, heard: heard) : self
    }

    private func closingRung(_ end: End) -> HintLadder {
        let isEmpty = half.allSatisfy(\.isWhitespace)
        return HintLadder(waiting: isEmpty ? waiting : waiting + [half], half: "", end: end, heard: heard)
    }

    // MARK: - When more is asked for

    /// The next rung and the ladder after it, or nil when none can be told now.
    public func next() -> (HintLadder, String)? {
        waiting.first.map { (HintLadder(waiting: Array(waiting.dropFirst()), half: half, end: end, heard: heard + 1), $0) }
    }
}

extension HintLadder: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "HintLadder(heard: \(heard), left: \(left))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["heard": heard, "left": left]) }
}
