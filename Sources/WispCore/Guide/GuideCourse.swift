import Foundation

/// One step of a guide that the person was shown.
public struct GuideStep: Equatable, Sendable {
    /// From 1. What the slip shows. Whether an answer still counts is what `GuideCourse.turn` says.
    public let number: Int
    /// What was said with it.
    public let words: String
    /// How it is known to be done. Any of these is enough, and with none only the person can say it.
    public let ends: [GuideEnd]
    /// Its control, as the list has it. "" if nobody knows.
    public let kind: String, name: String

    public init(number: Int, words: String = "", ends: [GuideEnd] = [], kind: String = "", name: String = "") {
        (self.number, self.words, self.ends, self.kind, self.name) = (number, words, ends, kind, name)
    }

    init(_ step: ForeseenStep, number: Int) { self.init(number: number, words: step.words, ends: step.ends, kind: step.kind, name: step.name) }

    /// To go to it once more. Nil without a name: nobody would find it.
    var foreseen: ForeseenStep? { name.isEmpty ? nil : ForeseenStep(ends: ends, kind: kind, name: name, words: words) }
}

/// A guide: what it is for, the steps so far, and those that are known ahead. A value, and every change is a new copy.
///
/// A step begins with its `@until`. What Claude says without one is a word about the step at hand ("almost, drag it further"), and changes nothing here.
public struct GuideCourse: Equatable, Sendable {
    /// Claude writes three at most, and may be asked for more while there are two.
    public static let mostAhead = 5

    public let goal: String
    /// The last one is the one that they are at.
    public private(set) var steps: [GuideStep]
    /// Not shown yet, the next one first.
    public private(set) var ahead: [ForeseenStep]
    /// Another number whenever another step is at hand, also after going back. An answer that was asked for with another number is thrown away.
    public private(set) var turn = 0
    /// All of it is done.
    public private(set) var isFinished = false
    private var reply = Reply()

    /// What has come of the reply that Claude is writing.
    private struct Reply: Equatable {
        /// Said before there was a line, so nobody knows yet what it belongs to.
        var words = ""
        /// Its step is there, and the rest of it belongs to that one.
        var hasStep = false
        /// It goes on with a second step, which nobody has asked for yet.
        var isPast = false
        /// How many of the steps ahead are from it.
        var ahead = 0
    }

    public var step: GuideStep? { steps.last }

    public init(goal: String, steps: [GuideStep] = [], ahead: [ForeseenStep] = []) { (self.goal, self.steps, self.ahead) = (goal, steps, ahead) }

    /// What comes of a line that Claude has written to the person. A goal begins a guide, and ends the one that went on, unless it only says the same again.
    public static func after(_ line: GuideLine, _ course: GuideCourse?) -> GuideCourse? {
        guard case let .goal(goal) = line else { return course?.taking(line) }
        if let course, !course.isFinished, course.goal.caseInsensitiveCompare(goal) == .orderedSame { return course }
        return GuideCourse(goal: goal).with { $0.turn = (course?.turn ?? -1) + 1 }
    }

    // MARK: - While Claude writes

    /// Claude begins to write. What it says from now on may be about another step.
    public func hearing() -> GuideCourse { with { $0.reply = Reply() } }

    /// With a line that Claude has written for the step at hand, or for the next one. A goal changes nothing here, see `after`.
    public func taking(_ line: GuideLine) -> GuideCourse {
        switch line {
        case .goal: return self
        case let .until(ends): return reply.hasStep ? with { $0.reply.isPast = true } : beginning(ends)
        case let .next(step):
            guard ahead.count < Self.mostAhead else { return self }
            return with { ($0.ahead, $0.reply.ahead) = (ahead + [step], reply.ahead + 1) }
        case .finished: return with { ($0.isFinished, $0.ahead) = (true, []) }
        }
    }

    /// With words that were said for the step at hand.
    public func saying(_ words: String) -> GuideCourse {
        guard reply.hasStep, let step else { return with { $0.reply.words = Self.joined(reply.words, words) } }
        // Behind its `@until` stands the rest of its sentence, or a second step. That one has a line of its own, so nothing of it is kept.
        guard !reply.isPast, step.words.isEmpty || reply.words.isEmpty else { return self }
        return replacing(GuideStep(number: step.number, words: Self.joined(step.words, words), ends: step.ends, kind: step.kind, name: step.name))
    }

    /// Claude has written all of it.
    /// - Parameter hasMarked: Whether it has marked something on a screen. Then it was a step, also if Claude has forgotten to say how it ends. Always false for an answer to
    ///   something that they asked in between: that marks whatever it is about.
    public func heardAll(hasMarked: Bool) -> GuideCourse {
        let isStep = !reply.hasStep && !isFinished && !reply.words.isEmpty && (hasMarked || steps.isEmpty)
        return (isStep ? beginning([]) : self).hearing()
    }

    private func beginning(_ ends: [GuideEnd]) -> GuideCourse {
        with {
            $0.steps = steps + [GuideStep(number: (step?.number ?? 0) + 1, words: reply.words, ends: ends)]
            $0.ahead = Array(ahead.suffix(reply.ahead))
            $0.turn = turn + 1
            $0.reply.hasStep = true
        }
    }

    // MARK: - From step to step

    /// With the control that is marked for the step at hand.
    public func about(kind: String, name: String) -> GuideCourse {
        guard let step else { return self }
        return replacing(GuideStep(number: step.number, words: step.words, ends: step.ends, kind: kind, name: name))
    }

    /// The step at hand is done, and one of those ahead is the next one. Without it the course stays where it is.
    /// - Parameter count: More than one if they have done several at once.
    public func goingOn(by count: Int = 1) -> GuideCourse {
        guard count > 0, ahead.count >= count else { return self }
        let first = (step?.number ?? 0) + 1
        let new = ahead.prefix(count).enumerated().map { GuideStep($1, number: first + $0) }
        return with { ($0.steps, $0.ahead, $0.turn, $0.reply) = (steps + new, Array(ahead.dropFirst(count)), turn + 1, Reply()) }
    }

    /// The step before is the one at hand again, and the one that they were at comes after it.
    public func goingBack() -> GuideCourse {
        guard steps.count > 1, let step else { return self }
        let ahead = step.foreseen.map { [$0] + self.ahead } ?? []
        return with { ($0.steps, $0.ahead, $0.turn, $0.reply, $0.isFinished) = (Array(steps.dropLast()), ahead, turn + 1, Reply(), false) }
    }

    private func replacing(_ step: GuideStep) -> GuideCourse { with { $0.steps = Array(steps.dropLast()) + [step] } }

    private static func joined(_ one: String, _ other: String) -> String {
        [one, other.trimmingCharacters(in: .whitespacesAndNewlines)].filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func with(_ change: (inout GuideCourse) -> Void) -> GuideCourse {
        var next = self
        change(&next)
        return next
    }
}
