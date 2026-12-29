/// One step of a guide that the person was shown.
public struct GuideStep: Equatable, Sendable {
    /// From 1. What comes back for an older one is thrown away.
    public let number: Int
    /// What was said with it.
    public let words: String
    /// How it is known to be done. Any of these is enough, and with none only the person can say it.
    public let ends: [GuideEnd]

    public init(number: Int, words: String = "", ends: [GuideEnd] = []) { (self.number, self.words, self.ends) = (number, words, ends) }
}

/// A guide: what it is for, the steps so far, and those that are known ahead. A value, and every change is a new copy.
public struct GuideCourse: Equatable, Sendable {
    public let goal: String
    /// The last one is the one that they are at.
    public let steps: [GuideStep]
    /// Not shown yet, the next one first.
    public let ahead: [ForeseenStep]

    public var step: GuideStep? { steps.last }

    public init(goal: String, steps: [GuideStep] = [], ahead: [ForeseenStep] = []) { (self.goal, self.steps, self.ahead) = (goal, steps, ahead) }

    /// With a line that Claude has written for the step at hand.
    public func taking(_ line: GuideLine) -> GuideCourse { self }

    /// With words that were said for the step at hand.
    public func saying(_ words: String) -> GuideCourse { self }

    /// The step at hand is done, and the first of those ahead is the next one. Without one it stays where it is.
    public func goingOn() -> GuideCourse { self }

    /// The step before is the one at hand again.
    public func goingBack() -> GuideCourse { self }
}
