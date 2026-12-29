/// Steps for things that Claude has not seen: "open System Settings, click "Appearance", click "Dark"" in one reply. Each look that is left out that way saves the
/// person two seconds.
///
/// Only a name counts there. A number of the list still means what Claude saw, and a pixel its picture.
extension StepRunner {
    private static let betweenTries: Duration = .milliseconds(40)

    /// The step with the number of what it names, once that is there. Waits for as long as the screen still changes, and not much longer.
    func withNumber(_ step: HandStep) async throws -> HandStep {
        guard let name = step.command.nameOfTarget else { return step }
        let begin = now()
        while true {
            try checkGate()
            try await rests()
            // What the step before has opened may only come up now.
            await follow(.beforeStep)
            if needsLook { throw HasToLook(isTheirDoing: false) }
            do {
                let command = step.command.aimed(at: try await parts.listing.number(of: name, for: step.command))
                numbered = (step.command, command)
                goesByNames = true
                return HandStep(command, risk: step.risk, isSafe: step.isSafe)
            } catch let failure as HandsFailure where [.notThere, .dimmed].contains(failure) {
                guard await mayStillCome(since: begin) else { throw failure }
            }
            try await Task.sleep(for: Self.betweenTries)
        }
    }

    /// Before the first step nothing is on its way, so Claude was wrong about the name.
    private func mayStillCome(since begin: ContinuousClock.Instant) async -> Bool {
        let time = HandsTiming.toCome, now = now()
        guard hasActed, now < begin + time.limit else { return false }
        return now < max(begin, await parts.settling.lastChange() ?? begin) + time.quiet
    }

    /// With the question turned off nobody looks at a step before it sends, pays or deletes something. So Claude has to have seen where it does, or the title of
    /// the window has to say that this is the chat that a step has just chosen.
    func checkIsSeen(_ concern: Concern?, in context: ActionContext) throws {
        guard concern != nil, !settings.askBeforeRisky, !ShortDoing.isOn else { return }
        let isElsewhere = concern == .risk(.send) && hasChosen.map { !Self.says(context.app?.window ?? "", $0) } ?? false
        if goesByNames || isElsewhere { throw HasToLook(isTheirDoing: false) }
    }

    /// "Sofia, See you at seven" is the chat with the title "Sofia".
    private static func says(_ title: String, _ row: String) -> Bool {
        let words = { (text: String) in text.lowercased().split { !$0.isLetter && !$0.isNumber } }
        return words(row).first.map(words(title).contains) ?? false
    }

    /// Whom the next message goes to depends on the row, the link or the tab that was clicked last.
    func noteChoice(_ command: HandCommand, in context: ActionContext) {
        guard case .click = command, let kind = context.kind, [.row, .cell, .link, .tab, .item].contains(kind) else { return }
        hasChosen = context.name
    }
}
