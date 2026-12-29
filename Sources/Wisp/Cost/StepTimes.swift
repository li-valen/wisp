/// When each step of a question was reached, counted from letting go of the keys or from pressing Return. Never what it was about.
struct StepTimes: Equatable {
    typealias Moment = ContinuousClock.Instant

    let start: Moment
    let isSpoken: Bool
    private(set) var reached: [Milestone: Duration] = [:]

    init(isSpoken: Bool, at start: Moment = .now) { (self.start, self.isSpoken) = (start, isSpoken) }

    /// Only the first time counts: a hint that is told later, or a board that is copied, reaches some of them again.
    func reaching(_ milestone: Milestone, at moment: Moment) -> StepTimes {
        guard reached[milestone] == nil else { return self }
        var next = self
        next.reached[milestone] = start.duration(to: moment)
        return next
    }
}
