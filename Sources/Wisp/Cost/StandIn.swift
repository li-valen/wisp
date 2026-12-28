import WispCore

extension ScreenQuestion {
    /// Answers when the chosen model is too busy.
    static let standIn = ClaudeModel.haiku

    /// Whether `standIn` may answer it. All looks of an answer stay with one model, so only the first one can go to another.
    var hasStandIn: Bool { !isFollowUp && model != Self.standIn }

    /// The same question to another model, with a count of its own.
    func asked(of model: ClaudeModel) -> ScreenQuestion {
        ScreenQuestion(prompt: prompt, images: images, history: history, model: model, isFollowUp: isFollowUp, system: system)
    }
}

extension AppState {
    /// Claude is too busy, also after another try. Fast is mostly less busy, and says that it is the one who answers: that fills the wait.
    ///
    /// Only with an API key, before the first word, and once: from then on the answer is Fast's, with all of its looks. The model that was
    /// chosen stays chosen.
    func standsIn(for reply: ArrivingReply) async throws -> Bool {
        guard reply.isNew, connection.kind == .apiKey, let question = reply.question, question.hasStandIn else { return false }
        try Task.checkCancellation()
        let other = question.asked(of: ScreenQuestion.standIn)
        answering?.model = other.model
        proofs.fastStepsIn()
        record.asked(other, insteadOf: question.model)
        let pieces = try await connector.ask(other, for: door.guest?.id)
        try Task.checkCancellation()  // or Wisp would talk after it was stopped
        reply.goOn(with: pieces, for: other)
        note("\(question.model.shortName) is too busy, so this is \(other.model.shortName).")
        return true
    }
}
