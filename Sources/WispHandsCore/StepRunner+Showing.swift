// What is only shown, or only waits.
extension StepRunner {
    func show(_ aim: Aim, for command: HandCommand) async {
        let stage = parts.stage
        await outcome(within: HandsTiming.flight) { await stage.approach(aim, for: command) }
    }

    func wait(_ seconds: Double?) async throws {
        await show(Aim(), for: .wait(seconds: seconds))
        // Without a number, settling after the step is the wait.
        if let seconds { try await words.cutting { try await Task.sleep(for: .seconds(seconds)) } }
    }

    /// How a reply ends, before Claude looks again. A wait there is not a step, so what they say only makes it shorter.
    func settlesAtTheEnd(isWait: Bool) async throws {
        guard isWait else { return try await settle(.endOfTurn) }
        try await words.shortening { [self] in try await settle(.endOfWait) }
        try checkGate()
    }
}

extension Aim {
    var isInFront: Bool { (context.app?.sight ?? .inFront) == .inFront }

    func with(_ hands: TheirHands, _ risk: Risk?) -> Aim {
        var next = self
        (next.theirHands, next.unaskedRisk) = (hands, risk)
        return next
    }
}
