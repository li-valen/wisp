/// Which press of Return answers the question before a risky step. The question comes up without warning while the user may be
/// typing somewhere else, and a Return that was meant for that text must not say yes. Esc and a click count at once.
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

    /// The state after a key press, and whether it is a yes.
    public func pressing(isReturn: Bool, isRepeat: Bool, at time: Double) -> (AnswerKeys, isYes: Bool) {
        let isYes = isReturn && !isRepeat && time - shownAt >= Self.readingTime && time - lastKeyAt >= Self.pause
        return (AnswerKeys(shownAt: shownAt, lastKeyAt: time), isYes)
    }
}
