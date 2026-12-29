/// How many looks a task has taken, and how many of them in a row have come to nothing.
struct TurnTally {
    private let limits: HandsLimits
    /// Counts from 1.
    private(set) var number = 1
    private var failedInARow = 0, disturbedInARow = 0
    private var again = SameAgain()

    init(_ limits: HandsLimits) { self.limits = limits }

    /// Whether the last steps were those of the look before, and nothing has changed either time.
    var isAgain: Bool { again.count > 0 }
    /// Whether the last reply ended because the person uses the window.
    var isDisturbed: Bool { disturbedInARow > 0 }

    /// A reply is over, and Claude has to look again. Returns why it may not.
    @MainActor
    mutating func ends(_ reply: ReplyPlayer) -> HandsLimit? {
        number += 1
        failedInARow = reply.hasFailed ? failedInARow + 1 : 0
        if failedInARow >= limits.failedTurnsInARow { return .failures }
        disturbedInARow = reply.isDisturbed ? disturbedInARow + 1 : 0
        if disturbedInARow >= limits.disturbedTurnsInARow { return .busy }
        return number > max(limits.turns, 1) ? .turns : nil
    }

    /// - Parameter look: What there is to see after these steps.
    mutating func goesInCircles(_ steps: [HandCommand], _ look: ScreenLook) -> Bool {
        again = again.after(steps, look: look)
        return again.count >= limits.sameInARow
    }
}
