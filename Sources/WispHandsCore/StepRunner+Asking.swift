// Asking before a step, and whether a yes still holds for it.
extension StepRunner {
    /// A yes is for what was asked about, and what has only now become risky was never asked about.
    func isStillRight(_ step: HandStep, _ first: ActionContext, _ last: ActionContext, _ concern: Concern?) -> Bool {
        let now = settings.askBeforeRisky ? self.concern(of: step, in: last) : nil
        if let concern {
            guard now == concern, last.isSamePlace(as: first), last.hasSameFocus(as: first) else { return false }
            return (concern != .risk(.send) || last.hasSameDraft(as: first)) && isSameByTitle(last.showsSame(as: first), .yes)
        }
        return now == nil && (!step.command.hasPixel || last.isSameThing(as: first))
    }

    func concern(of step: HandStep, in context: ActionContext) -> Concern? {
        let typed = memory.typed(before: context)
        if let risk = RiskJudge.risk(of: step, in: context, typed: typed) { return .risk(risk) }
        return memory.yes.missing(RiskJudge.changes(by: step.command, in: context, typed: typed), asked: settings.asked) {
            RiskJudge.thing(of: step.command, in: context, typed: typed)
        }.map(Concern.change)
    }

    /// What cannot be taken back once the step is done. After "Upgrade" or "Start free trial" nobody has paid yet.
    func risk(of concern: Concern, in context: ActionContext) -> Risk? {
        guard case let .risk(risk) = concern else { return nil }
        return risk == .pay && RiskJudge.onlyMayCost(context.name, in: context) ? nil : risk
    }

    /// With the question turned off, whatever they have asked for is done. What nobody has asked for is left alone if it takes something with it for good: a text
    /// that was not saved, a file that is replaced, the half of a command that they have begun to write, or all that is open when the Mac restarts.
    func checkIsWanted(_ concern: Concern?) throws {
        switch concern {
        case .risk(.delete) where !settings.mayLose: throw HandsFailure.unwantedLoss
        case let .change(change) where change.isAboutTheWholeMac: throw HandsFailure.unwantedLoss
        case .risk, .change, nil: break
        }
    }

    /// Wisp cannot tell what it would do, so Claude has to say it, who sees the thing. That costs a look, and asks the person nothing. With the question turned
    /// off only the line of a terminal has to be known.
    func checkIsKnown(_ part: HandStep, of step: HandStep, in context: ActionContext) throws {
        guard step.risk == nil, !step.isSafe, settings.askBeforeRisky || !ShortDoing.isOn else { return }
        if settings.askBeforeRisky, RiskJudge.isUnknown(part.command, in: context) { throw HandsFailure.noName }
        if part.command.pressesReturn, context.line == nil, RiskJudge.isTerminal(context) { throw HandsFailure.unknownLine }
    }

    /// Returns after a yes. Meanwhile the task's time stands still, and Esc stops it as ever. Whatever they say to the task instead takes the question away.
    func ask(_ question: RiskQuestion) async throws {
        let hasGoneOn = await hasGoneOn()
        clock.pause()
        let stage = parts.stage
        let hands = parts.hands
        let limit = limits.answer, answer: Bool?
        do {
            answer = try await words.cutting { await outcome(within: limit) { await stage.confirm(question) { await hands.comeForward() } } }
        } catch is TheySpoke {
            clock.start()
            throw HandsFailure.notAnswered
        }
        guard answer == true else {
            let reason: StopReason = answer == nil ? .unanswered : .declined
            // If the task was stopped in the meantime, that reason stays.
            stop.halt(reason)
            throw HandsStopped(reason: reason)
        }
        clock.start()
        // The click on it is no sign that they do something else, and what they did before it was no secret to them.
        theirs = theirs.answered(at: now(), hadGoneOn: hasGoneOn)
    }
}
