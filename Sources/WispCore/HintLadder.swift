/// The help that is written but not told yet, one rung at a time. The first rung is told as it arrives and is never in here.
///
/// It exists only in memory, and nothing prints its rungs: a description of it says how many there are.
public struct HintLadder: Equatable, Sendable {
    /// The first one included. What Claude writes beyond that belongs to the last.
    public static let mostRungs = 4

    /// Whole rungs that wait, the next one first.
    private let waiting: [String]
    /// The rung that is still arriving.
    private let half: String
    /// How many rungs were told.
    public let heard: Int
    /// The answer was cut off, so its end is missing.
    public let isCut: Bool

    /// The rungs that can be told now.
    public var left: Int { waiting.count }
    /// Whether there was more than the person got to hear.
    public var hasUnheard: Bool { left > 0 || isCut }

    /// The first rung is over, and the next one arrives.
    public init() {
        self.init(waiting: [], half: "", heard: 1, isCut: false)
    }

    private init(waiting: [String], half: String, heard: Int, isCut: Bool) {
        self.waiting = waiting
        self.half = half
        self.heard = heard
        self.isCut = isCut
    }

    // MARK: - While the answer arrives

    public func adding(_ text: String) -> HintLadder {
        HintLadder(waiting: waiting, half: half + text, heard: heard, isCut: isCut)
    }

    /// Another `@hold` came.
    public func endingRung() -> HintLadder {
        heard + left + 1 < Self.mostRungs ? closingRung() : self
    }

    /// The answer is complete.
    public func arrived() -> HintLadder { closingRung() }

    /// The answer was stopped. Whole rungs stay, and half a rung is worth nothing.
    public func cut() -> HintLadder { HintLadder(waiting: waiting, half: "", heard: heard, isCut: true) }

    private func closingRung() -> HintLadder {
        let isEmpty = half.allSatisfy(\.isWhitespace)
        return HintLadder(waiting: isEmpty ? waiting : waiting + [half], half: "", heard: heard, isCut: isCut)
    }

    // MARK: - When more is asked for

    /// The next rung and the ladder after it, or nil when none is left.
    public func next() -> (HintLadder, String)? {
        waiting.first.map { (telling(1), $0) }
    }

    /// Everything that is left, in order.
    public func rest() -> (HintLadder, [String]) { (telling(left), waiting) }

    private func telling(_ count: Int) -> HintLadder {
        HintLadder(waiting: Array(waiting.dropFirst(count)), half: "", heard: heard + count, isCut: isCut)
    }
}

extension HintLadder: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "HintLadder(heard: \(heard), left: \(left))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["heard": heard, "left": left]) }
}
