import Foundation
import WispCore
import WispHandsCore

/// What is known about the last question and its answer without a word of either: what it cost, how long each step took, and what went
/// wrong last. In memory only, and gone when Wisp quits. The panel shows the cost, and "Copy a report" has all of it.
@MainActor
final class AnswerRecord: ObservableObject {
    /// One look of Claude at the screens.
    struct Look {
        let model: ClaudeModel
        let askedAt: ContinuousClock.Instant
        let meter: TokenMeter
    }

    /// The looks of the answer that is shown.
    @Published private(set) var shown: [Look] = []
    /// The looks of the one that arrives now, or that came to nothing.
    private(set) var looks: [Look] = []
    private(set) var times: StepTimes? {
        // The first mark of a short answer can come when the panel shows that already.
        didSet { if let times, times.start == shownTimes?.start { shownTimes = times } }
    }
    /// The same of the answer that is shown.
    @Published private(set) var shownTimes: StepTimes?
    private(set) var trouble: Trouble?
    /// How a task ended. Nil for an answer that did nothing on the Mac, and for one that broke.
    private(set) var end: String?
    /// The model that was chosen when another one stepped in.
    private(set) var chosen: ClaudeModel?
    private var shownChosen: ClaudeModel?
    private var releasedAt: ContinuousClock.Instant?
    /// What is known about an answer that waits while something is said in the middle of it, see AppState+Paused.swift.
    private var waiting: (looks: [Look], times: StepTimes?, chosen: ClaudeModel?, end: String?)?

    /// What the answer that is shown took.
    var cost: AnswerCost? {
        guard let first = shown.first else { return nil }
        return AnswerCost(looks: shown.map(\.meter.count), standIn: shownChosen == nil ? nil : first.model)
    }

    // MARK: - While a question is answered

    /// A question, also one that never gets as far as Claude. Nothing of the one before may be left next to it, but the panel still shows
    /// that answer with its cost. Call it when the answer before is stopped, which settles it.
    /// - Parameters:
    ///   - isSpoken: Then it counts from the last `.released`.
    ///   - besideAnswer: Whether an answer waits that may still go on. Then `goesOn` brings back what is known about it.
    func begin(isSpoken: Bool, besideAnswer: Bool = false, at now: ContinuousClock.Instant = .now) {
        waiting = besideAnswer ? waiting ?? (looks, times, chosen, end) : nil
        times = StepTimes(isSpoken: isSpoken, at: isSpoken ? releasedAt ?? now : now)
        (looks, chosen, end) = ([], nil, nil)
    }

    /// It was no question. The answer that waited has the record again.
    func goesOn() {
        guard let waiting else { return }
        (looks, times, chosen, end) = waiting
        self.waiting = nil
    }

    /// The answer that waited is over, and settled if any of it was heard.
    func waitIsOver() { waiting = nil }

    func mark(_ milestone: Milestone, at now: ContinuousClock.Instant = .now) {
        // Two taps open the panel, and they are no question. Only `begin` knows which it was.
        guard milestone != .released else { return releasedAt = now }
        times = times?.reaching(milestone, at: now)
    }

    /// Claude is asked. Whatever is no follow-up begins another answer.
    /// - Parameter chosen: The model that was too busy, if this one steps in for it.
    func asked(_ question: ScreenQuestion, insteadOf chosen: ClaudeModel? = nil, at now: ContinuousClock.Instant = .now) {
        let look = Look(model: question.model, askedAt: now, meter: question.meter)
        if !question.isFollowUp { (looks, self.chosen, end) = ([], chosen, nil) }
        looks += [look]
    }

    /// Claude is asked for something that belongs to the answer that is shown, such as how a picture of it moves.
    func askedMore(_ question: ScreenQuestion, at now: ContinuousClock.Instant = .now) {
        shown += [Look(model: question.model, askedAt: now, meter: question.meter)]
        tellWhenWhole()
    }

    /// The answer is the one that the panel shows now, whole or as far as it came. If one waits, it is that.
    func settle() {
        (shownChosen, shown, shownTimes) = waiting.map { ($0.chosen, $0.looks, $0.times) } ?? (chosen, looks, times)
        tellWhenWhole()
    }

    private func tellWhenWhole() {
        for look in shown where !look.meter.count.isWhole {
            look.meter.whenWhole { [weak self] in Task { @MainActor in self?.objectWillChange.send() } }
        }
    }

    // MARK: - How it ended

    func ended(_ outcome: HandsOutcome) {
        end = switch outcome {
        case .answered: nil
        case .done: "done"
        case let .stopped(reason): "stopped (\(Trouble.caseName(of: reason) ?? ""))"
        case let .gaveUp(limit): "gave up (\(Trouble.caseName(of: limit) ?? ""))"
        }
    }

    func failed(_ name: String, at date: Date = .now) { trouble = Trouble(name: name, date: date) }
}
