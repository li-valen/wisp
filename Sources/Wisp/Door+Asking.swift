import WispDoor
import WispHandsCore

/// A task in plain words. It takes the way of a typed question, so everything that Wisp can do is there, also what it does without Claude. But
/// nobody hears the answer: it goes back through the door.
extension Door {
    /// In bytes. A task takes a few sentences, and much more than this would hold up the whole app, with the person's Stop.
    private static let longestAsk = 50_000

    func ask(_ words: String, for visitor: DoorVisitor) -> Result<DoorTask, DoorReport> {
        guard let state else { return .failure(DoorReport("Wisp is being closed.", hasFailed: true)) }
        if let refusal = refusal(for: visitor) { return .failure(refusal) }
        guard words.contains(where: { !$0.isWhitespace }) else { return .failure(DoorReport("Say what Wisp should do.", hasFailed: true)) }
        guard words.utf8.count <= Self.longestAsk else { return .failure(DoorReport("That is too long for Wisp. Say in a few sentences what it should do.", hasFailed: true)) }
        let task = DoorTask(words, for: visitor, after: state.notice)
        begin(task, for: visitor) { state.ask(words) }
        // Wisp answers some things by itself, and those are over at once.
        guard state.phase == .thinking || state.commandAtWork != nil else { return .success(task) }
        state.speaker.paper.show(task: SlipText.task(words, for: visitor.sender.name))
        guard state.phase == .thinking else { return .success(task) }
        state.connector.warmGuest(visitor.id, model: state.model, system: state.systemForWhoeverAsks)
        return .success(task)
    }

    /// The work is over. Mostly there was an answer long before, and this does nothing.
    func ended(_ task: DoorTask) {
        guard !task.isOver, let state else { return }
        guard task.work?.isCancelled != true else { return finish(task, DoorWords.stopped(task, isLocked: state.shortcut == .locked)) }
        if task.work == state.replyTask, case let .failed(reason) = state.phase { return finish(task, DoorWords.cut(reason, task)) }
        // Wisp needed no Claude for it. What stands in the panel may be older.
        let shown = state.notice == task.noticeBefore ? nil : state.notice
        finish(task, DoorReport(task.said.isEmpty ? shown ?? "Done." : task.said.joined(separator: " "), hasFailed: task.hasTrouble))
    }

    /// Whoever sees that it is over must not see a slip any more that says something else.
    func finish(_ task: DoorTask, _ report: DoorReport, look: [DoorPart]? = []) {
        if task === current { state?.speaker.paper.show(task: nil) }
        task.finish(report, look: look)
    }

    // MARK: - What the app asks while it answers

    /// The line of `AppState.prompt` for a question that came through the door, and for the person's own what was done there since the last one.
    var note: String? { isAsking ? current.map { DoorWords.note(from: $0.sender.name) } : whatWasDone }

    /// Takes a sentence that would be said, if nobody is there to hear it.
    func hears(_ sentence: String) -> Bool {
        guard isAsking, let current else { return false }
        current.said += [sentence]
        return true
    }

    /// What Wisp says by itself when a task did not come to its end, where the words for the person would not do. Nil where they do.
    func lastWords(for end: HandsOutcome) -> String? {
        guard guest != nil, let words = DoorWords.last(end) else { return nil }
        current?.hasTrouble = true
        return words
    }

    /// All of an answer from Claude is here.
    func answered(_ answer: String) {
        guard isAsking, let current, let state else { return }
        finish(current, DoorWords.answered([answer, newText].compactMap { $0 }.joined(separator: "\n\n"), state.hands.log.trace))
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

    /// What a task waits for stands on the slip, which can be seen while the companion is hidden, too. The message in the panel stays as it is.
    /// - Returns: Whether it is for somebody at the door.
    func waits(for wait: HandsWait?) -> Bool {
        guard let guest, let paper = state?.speaker.paper else { return false }
        if let wait {
            let next = SlipText.waiting(for: wait, guest.sender.name)
            slip = slip ?? paper.task
            // This comes several times a second, and a slip that is told again begins to wait anew before it comes up.
            if paper.task != next { paper.show(task: next) }
        } else if let slip {
            paper.show(task: slip)
            self.slip = nil
        }
        return true
    }

    /// Meanwhile the slip is away, because the question says for whom it is as well.
    func asking(_ ask: () async -> Bool) async -> Bool {
        state?.isAsking = true
        defer { state?.isAsking = false }
        guard guest != nil, let paper = state?.speaker.paper else { return await ask() }
        let slip = paper.task
        paper.show(task: nil)
        let isYes = await ask()
        if isYes, isAsking { paper.show(task: slip) }
        return isYes
    }
}
