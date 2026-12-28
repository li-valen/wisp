import WispDoor
import WispHandsCore

/// A task in plain words. It takes the way of a typed question, so everything that Wisp can do is there, also what it does without Claude. But
/// nobody hears the answer: it goes back through the door.
extension Door {
    func ask(_ words: String, for visitor: DoorVisitor) -> Result<DoorTask, DoorReport> {
        guard let state else { return .failure(DoorReport("Wisp is being closed.", hasFailed: true)) }
        if let refusal = refusal(for: visitor) { return .failure(refusal) }
        guard words.contains(where: { !$0.isWhitespace }) else { return .failure(DoorReport("Say what Wisp should do.", hasFailed: true)) }
        let task = DoorTask(words, for: visitor, log: state.hands.log)
        begin(task, for: visitor) { state.ask(words) }
        // Wisp answers some things by itself, and those are over at once.
        if state.phase == .thinking { state.speaker.paper.show(heard: words, from: visitor.sender.name) }
        return .success(task)
    }

    /// - Parameter start: Hands it to Wisp, and returns at once.
    func begin(_ task: DoorTask, for visitor: DoorVisitor, _ start: () -> Void) {
        (visitor.task, current) = (task, task)
        isBeginning = true
        start()
        isBeginning = false
        task.work = state?.replyTask
        Task {
            await task.work?.value
            ended(task)
        }
    }

    /// The work is over. Mostly there was an answer long before, and this does nothing.
    private func ended(_ task: DoorTask) {
        guard !task.isOver, let state else { return }
        let isReplaced = state.replyTask != nil && state.replyTask != task.work
        if !isReplaced, case let .failed(reason) = state.phase { return task.finish(DoorReport(reason, hasFailed: true)) }
        guard task.work?.isCancelled != true else {
            // The person may have begun something else by now, and then the notes are about that.
            return task.finish(DoorWords.stopped(task, isKnown: !isReplaced, isLocked: state.shortcut == .locked))
        }
        // Wisp needed no Claude for it.
        task.finish(DoorReport(task.said.isEmpty ? state.notice ?? "Done." : task.said.joined(separator: " ")))
    }

    // MARK: - What the app asks while it answers

    /// The line of `AppState.prompt` for a question that came through the door. Nil for the person's own.
    var note: String? { isAsking ? current.map { DoorWords.note(from: $0.sender.name) } : nil }

    /// Takes a sentence that would be said, if nobody is there to hear it.
    func hears(_ sentence: String) -> Bool {
        guard isAsking, let current else { return false }
        current.said += [sentence]
        state?.speaker.paper.answerBegins()
        return true
    }

    /// All of an answer from Claude is here.
    func answered(_ answer: String) {
        guard isAsking, let current, let state else { return }
        current.finish(DoorWords.answered([answer, newText].compactMap { $0 }.joined(separator: "\n\n"), state.hands.log.trace))
    }

    /// What Claude has written on a board all the same. Its words only say that it is there.
    private var newText: String? {
        guard let drawings = state?.drawings, let board = drawings.newText else { return nil }
        return "On a board on the screen:\n" + ContinuedText.page(of: ContinuedText.sheets(of: board, among: drawings.boards)).plainText
    }

    /// Whoever sees the question before a risky step has to know that they did not ask for it themselves.
    func signed(_ question: RiskQuestion) -> RiskQuestion {
        guard isAsking, let current else { return question }
        var signed = question
        signed.asker = current.sender.name
        return signed
    }
}
