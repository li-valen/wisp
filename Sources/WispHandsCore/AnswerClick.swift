/// When a click on "Go ahead" counts. The question comes up without warning, and what was meant for the window behind it must not say
/// yes. A no counts at once.
public struct AnswerClick: Equatable, Sendable {
    /// How long the question has to be there, so that it can have been read.
    static let readingTime = 1.0

    private let shownAt: Double

    /// Seconds on a clock that only runs forward.
    public init(shownAt: Double) { self.shownAt = shownAt }

    public func counts(at time: Double) -> Bool { time - shownAt >= Self.readingTime }
}
