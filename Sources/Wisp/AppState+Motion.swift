import WispCanvas
import WispCore
import WispVisuals

/// What moves on the boards: the setting for it, and asking Claude how something moves that came as a still picture.
extension AppState {
    func connectMotion() {
        drawings.motion.setting = { [defaults] in MotionSetting(saved: defaults.string(forKey: MotionSetting.key)) }
        drawings.motion.onWantsSteps = { [weak self] in self?.fetchSteps(of: $0) ?? false }
    }

    /// Not while an answer still arrives: the connection takes one question at a time. The voice may go on meanwhile, and the next question
    /// ends this one.
    private func fetchSteps(of id: OpenBoard.ID) -> Bool {
        guard draft == nil, let stage = drawings.boards.first(where: { $0.id == id })?.board.stage else { return false }
        if let problem = setupProblem(for: .typing) {
            notice = problem.message
            return false
        }
        stepsTask?.cancel()
        stepsTask = Task { [self] in
            do {
                let steps = try await steps(for: stage)
                try Task.checkCancellation()
                if !drawings.take(steps, for: id) { drawings.motion.stepsFailed(id) }
            } catch {
                drawings.motion.stepsFailed(id)
                if !Task.isCancelled { notice = connector.failure(from: error).localizedDescription }
            }
        }
        return true
    }

    private func steps(for stage: Stage) async throws -> [StageCommand] {
        let question = ScreenQuestion(prompt: StagePrompt.request(for: stage), images: [], history: [], model: model, system: system)
        var (splitter, pieces) = (VisualSplitter(), [VisualPiece]())
        for try await piece in try await connector.ask(question) { pieces += splitter.feed(piece) }
        connector.answerEnded()
        return (pieces + splitter.finish()).compactMap { piece in
            guard case let .stage(command) = piece else { return nil }
            return command
        }
    }
}
