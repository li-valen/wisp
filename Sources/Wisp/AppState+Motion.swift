import Foundation
import WispCanvas
import WispCore
import WispMath
import WispVideo
import WispVisuals

/// What moves on the boards: the setting for it, and asking Claude how something moves that came as a still picture.
extension AppState {
    func connectMotion() {
        drawings.motion.setting = { [defaults] in MotionSetting(saved: defaults.string(forKey: MotionSetting.key)) }
        drawings.motion.onWantsSteps = { [weak self] in self?.fetchSteps(of: $0) ?? false }
        drawings.onFilm = { [weak self] in self?.film($0, isSilent: $1) }
        drawings.films.onEnd = { [weak self] id, end in
            switch end {
            case .done: self?.filmEnded(of: id, "The video is saved.")
            case let .failed(reason): self?.filmEnded(of: id, reason)
            case .waiting, .making, .cancelled: break
            }
        }
    }

    /// It stands on a slip beside the board. Whoever has closed that sees it beside the ember.
    private func filmEnded(of board: OpenBoard.ID, _ words: String) {
        if drawings.boards.contains(where: { $0.id == board }) { Announcer.announce(words) } else { tellThePerson(words) }
    }

    /// In the background, into the folder for pictures. With the voice if the answer was spoken.
    func film(_ board: OpenBoard, isSilent: Bool) {
        guard let picture = board.laidOut.picture else { return }
        let voice = isSilent || !Switch.speakAnswers.isOn(in: defaults) ? nil : speaker.narration(of: board.words)
        let folder = SaveFolder(boardFolder) { ShelfFile.name(title: $0, date: .now, type: $1, number: $2) }
        shelf.hold(board.id)
        drawings.films.make(VideoOrder(picture, title: MathText.spoken(board.board.title), id: board.id), with: InkFilm(into: folder, saying: voice))
    }

    /// The answer or the task that goes on is not disturbed by it, and the next question ends it.
    private func fetchSteps(of id: OpenBoard.ID) -> Bool {
        guard let stage = drawings.boards.first(where: { $0.id == id })?.board.stage else { return false }
        if let problem = setupProblem(for: .typing) {
            tellThePerson(problem.message)
            return false
        }
        stepsTask?.cancel()
        if let stepsBoard, stepsBoard != id { drawings.motion.stepsNotWanted(stepsBoard) }
        stepsBoard = id
        stepsTask = Task { [self] in
            do {
                let steps = try await steps(for: stage)
                try Task.checkCancellation()
                if !drawings.take(steps, for: id) { drawings.motion.stepsFailed(id) }
            } catch {
                // Another question or Escape has ended this one, and nothing went wrong.
                guard !Task.isCancelled else { return }
                drawings.motion.stepsFailed(id)
                tellThePerson(connector.failure(from: error).localizedDescription)
            }
        }
        return true
    }

    /// Who asks for the steps. With the plan the person's own process would take this for a part of their talk, and a new one gets what was said before only
    /// with its first question.
    private static let stepsAsker = UUID()

    private func steps(for stage: Stage) async throws -> [StageCommand] {
        defer { connector.endGuest(Self.stepsAsker) }
        let question = ScreenQuestion(prompt: StagePrompt.request(for: stage), images: [], history: [], model: model, system: system)
        ownRecord.askedMore(question)  // whoever clicks there is the person
        var (splitter, pieces) = (VisualSplitter(), [VisualPiece]())
        for try await piece in try await connector.ask(question, for: Self.stepsAsker) { pieces += splitter.feed(piece) }
        return (pieces + splitter.finish()).compactMap { piece in
            guard case let .stage(command) = piece else { return nil }
            return command
        }
    }
}
