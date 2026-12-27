/// Which press of Return answers the question before a risky step. The question comes up without warning while the user may be
/// typing or clicking somewhere else, and what was meant for that must not say yes. A no counts at once.
public struct AnswerKeys: Equatable, Sendable {
    /// How long the question has to be there, so that it can have been read.
    static let readingTime = 0.7
    /// How long no key may have been pressed before the Return.
    static let pause = 0.5

    private let shownAt: Double
    private let lastKeyAt: Double

    /// Seconds on a clock that only runs forward. `lastKeyAt` is the last key press before the question came up, in any app.
    public init(shownAt: Double, lastKeyAt: Double) {
        self.shownAt = shownAt
        self.lastKeyAt = lastKeyAt
    }

    /// Whether a click on the button for yes counts. The question opens where the pointer may be, right before a click.
    public func takesClick(at time: Double) -> Bool { time - shownAt >= Self.readingTime }

    /// The state after a key press, and whether it is a yes.
    public func pressing(isReturn: Bool, isRepeat: Bool, at time: Double) -> (AnswerKeys, isYes: Bool) {
        let isYes = isReturn && !isRepeat && time - shownAt >= Self.readingTime && time - lastKeyAt >= Self.pause
        return (AnswerKeys(shownAt: shownAt, lastKeyAt: time), isYes)
    }
}
