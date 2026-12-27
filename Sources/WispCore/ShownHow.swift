import Foundation

/// What Wisp has just shown on the screen, so that the person can hand it over without saying it again.
public struct ShownHow: Equatable, Sendable {
    /// Later, "do it for me" probably means something else.
    public static let lifetime: Duration = .seconds(180)

    /// In the person's words.
    public let question: String
    /// Only what was spoken.
    public let answer: String
    /// The names on the marks, in the order they were drawn. Not where they were: by now that is out of date.
    public let labels: [String]
    /// The app that was in front. Nil when that is not known.
    public let app: String?
    public let shownAt: ContinuousClock.Instant

    public init(question: String, answer: String, labels: [String], app: String?, at shownAt: ContinuousClock.Instant) {
        self.question = question
        self.answer = answer
        self.labels = labels.filter { !$0.allSatisfy(\.isWhitespace) }
        self.app = app
        self.shownAt = shownAt
    }

    /// Otherwise it was explained and not shown how to do it, and only plain words hand it over.
    public var isHowTo: Bool { HowTo.isAsked(in: question) }

    public func isFresh(at now: ContinuousClock.Instant) -> Bool { shownAt.duration(to: now) < Self.lifetime }
}
