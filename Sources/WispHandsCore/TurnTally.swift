/// How many looks a task has taken, and how many of them in a row have come to nothing.
struct TurnTally {
    private let limits: HandsLimits
    /// Counts from 1.
    private(set) var number: Int
    private let last: Int
    private var failedInARow = 0, disturbedInARow = 0
    private var again = SameAgain()

    init(_ limits: HandsLimits) { self.init(limits, number: 1, last: max(limits.turns, 1)) }
    private init(_ limits: HandsLimits, number: Int, last: Int) { (self.limits, self.number, self.last) = (limits, number, last) }

    /// With all of the limits there again: what they have said gives the task another aim, so it may take as long as a new one.
    var anew: TurnTally { TurnTally(limits, number: number, last: number + max(limits.turns, 1) - 1) }
    /// Whether the last steps were those of the look before, and nothing has changed either time.
    var isAgain: Bool { again.count > 0 }
    /// Whether the last reply ended because the person uses the window.
    var isDisturbed: Bool { disturbedInARow > 0 }

    /// A reply is over, and Claude has to look again. Returns why it may not.
    /// - Parameter isBrokenOff: Whether they have said something in the middle of it.
    @MainActor
    mutating func ends(_ reply: ReplyPlayer, isBrokenOff: Bool) -> HandsLimit? {
        number += 1
        guard !isBrokenOff else { return nil }
        failedInARow = reply.hasFailed ? failedInARow + 1 : 0
        if failedInARow >= limits.failedTurnsInARow { return .failures }
        disturbedInARow = reply.isDisturbed ? disturbedInARow + 1 : 0
        if disturbedInARow >= limits.disturbedTurnsInARow { return .busy }
        return number > last ? .turns : nil
    }

    /// - Parameter look: What there is to see after these steps.
    mutating func goesInCircles(_ steps: [HandCommand], _ look: ScreenLook) -> Bool {
        again = again.after(steps, look: look)
        return again.count >= limits.sameInARow
    }
}
