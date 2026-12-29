import Foundation
import WispCore

/// Answers questions through the user's own Claude plan, by keeping one official `claude` process ready.
///
/// The process remembers the conversation. Every question also brings the earlier exchanges along as text, but only the
/// first question to a new process passes them on. At most one question is with the process at a time, and the next is only
/// sent once the previous one has ended for good, so a cancelled answer can never run into a new one.
///
/// A question that failed ends its process. The process would remember it, pictures included, and send it again with the next
/// question, although the app has forgotten it.
///
/// Every failure arrives as a `PlanError`, except a cancelled answer, which ends with `CancellationError`.
actor PlanClient {
    private struct Settings: Equatable {
        let model: ClaudeModel
        let system: String
    }

    private struct Question {
        let id: Int
        let images: [ScreenImage]
        let prompt: String
        let history: [Exchange]
        let settings: Settings
        let reply: AsyncThrowingStream<String, Error>.Continuation
        let isFollowUp: Bool
        let meter: TokenMeter?
        var isRetry = false
    }

    private struct Session {
        let id: Int
        let settings: Settings
        let process: PlanProcess
        /// Everything that it was sent, follow-ups included. A very long one counts several times.
        var turns = 0
        var questions = 0
    }

    private struct Turn {
        let question: Question
        let startedAt = ContinuousClock.now
        var lastSignAt = ContinuousClock.now
        var text = ""
        var problem: PlanError?
        var cancellation: Cancellation?

        /// What was not streamed of an answer that ended with `end`, or nil if the words so far are from an attempt that was
        /// given up.
        func rest(before end: String) -> String? {
            if text.hasSuffix(end) { return "" }
            return end.hasPrefix(text) ? String(end.dropFirst(text.count)) : nil
        }

        /// The status says best why an answer failed: for an overload, Claude Code's own code is only "server_error". When
        /// nobody is signed in, there is no status.
        func reason(_ status: PlanError) -> PlanError {
            guard case .other = status else { return status }
            return problem ?? status
        }
    }

    private struct Cancellation {
        let requestID: String
        let at = ContinuousClock.now
        var hasReceipt = false
        var hasEnded = false
    }

    /// The same words as with the API key.
    private static let connectionLost = PlanError.other("The connection was lost.")

    private let setup: PlanSetup
    private var session: Session?
    private var stopping: [Int: PlanProcess] = [:]
    private var turn: Turn?
    private var waiting: Question?
    private var limitResetsAt: Date?
    private var watchdog: Task<Void, Never>?
    private var lastID = 0

    init(setup: PlanSetup = .standard) {
        self.setup = setup
    }

    deinit {
        // Nobody is left to finish these, and an unfinished answer would keep its reader waiting forever.
        waiting?.reply.finish(throwing: CancellationError())
        turn?.question.reply.finish(throwing: CancellationError())
        watchdog?.cancel()
        session?.process.stop()
    }

    // MARK: - Use

    /// Starts the process ahead of a question. Does nothing while a question is being answered.
    func warm(model: ClaudeModel, system: String) throws {
        guard turn == nil, waiting == nil else { return }
        if isSessionFull { closeSession() }
        try openSession(Settings(model: model, system: system))
    }

    /// Asks a question and hands back the answer as it is written. A question still in progress is cancelled first.
    /// `history` is the conversation so far, for a process that has not heard it. A follow-up belongs to the question before it, and
    /// stays with the process that knows the pictures of that one.
    func ask(
        images: [ScreenImage],
        prompt: String,
        history: [Exchange] = [],
        model: ClaudeModel,
        system: String,
        isFollowUp: Bool = false,
        meter: TokenMeter? = nil,
        onEnd: @escaping @Sendable () -> Void = {}
    ) -> AsyncThrowingStream<String, Error> {
        cancel()
        let (stream, reply) = AsyncThrowingStream<String, Error>.makeStream()
        let settings = Settings(model: model, system: system)
        let question = Question(
            id: nextID(), images: images, prompt: prompt, history: history, settings: settings, reply: reply, isFollowUp: isFollowUp, meter: meter
        )
        reply.onTermination = { [weak self] reason in
            onEnd()
            guard case .cancelled = reason else { return }
            Task { [weak self] in await self?.cancel(question: question.id) }
        }
        waiting = question
        sendWaitingQuestion()
        return stream
    }

    /// Stops the current answer. The process and the conversation stay.
    func cancel() {
        dropWaitingQuestion()
        interruptTurn()
    }

    private func dropWaitingQuestion() {
        waiting?.reply.finish(throwing: CancellationError())
        waiting = nil
    }

    private func interruptTurn() {
        guard let current = turn, current.cancellation == nil else { return }
        current.question.reply.finish(throwing: CancellationError())

        let requestID = "wisp-\(nextID())"
        turn?.cancellation = Cancellation(requestID: requestID)
        do {
            session?.process.send(try PlanInput.interrupt(id: requestID))
            watch(current.question.id)
        } catch {
            closeSession()
        }
    }

    /// Makes the process forget the conversation, by replacing it.
    func resetConversation() {
        cancel()
        guard let old = session, old.turns > 0 else { return }
        closeSession()
        // A failure here is not lost: the next question tries again and reports it.
        try? openSession(old.settings)
    }

    /// Ends the current process and any still quitting. Returns once they are gone. A question asked after this call starts
    /// a new process, even if this call has not returned yet.
    func shutdown() async {
        cancel()
        closeSession()
        for process in stopping.values { await process.waitForExit() }
    }

    // MARK: - Process

    private func openSession(_ settings: Settings) throws {
        if let session, session.settings == settings { return }
        closeSession()
        let process = try PlanProcess(
            setup: setup,
            arguments: PlanCommand.arguments(model: settings.model, system: settings.system)
        )
        let id = nextID()
        session = Session(id: id, settings: settings, process: process)
        Task { [weak self] in
            for await line in process.lines {
                process.noteRead(line)
                let (event, tokens) = PlanOutput.read(line)
                await self?.receive(event, tokens, from: id)
            }
            await self?.outputEnded(id)
            await process.waitForExit()
            await self?.forgetProcess(id)
        }
    }

    /// Lets go of the process at once; it finishes quitting on its own. Anything it still says is ignored.
    private func closeSession() {
        watchdog?.cancel()
        turn = nil
        guard let old = session else { return }
        session = nil
        stopping[old.id] = old.process
        old.process.stop()
    }

    private func forgetProcess(_ id: Int) {
        stopping[id] = nil
    }

    /// The process quit by itself, or can no longer be understood.
    private func outputEnded(_ id: Int) {
        guard session?.id == id else { return }
        let interrupted = turn
        closeSession()
        if let interrupted, interrupted.cancellation == nil { recover(interrupted) }
        sendWaitingQuestion()
    }

    /// A process can die while idle, for example during an update. If no word was spoken yet, one retry goes unnoticed.
    private func recover(_ turn: Turn) {
        guard turn.text.isEmpty, !turn.question.isRetry else {
            return turn.question.reply.finish(throwing: turn.problem ?? PlanError.stopped)
        }
        var question = turn.question
        question.isRetry = true
        question.meter?.asksAgain()
        waiting = question
    }

    // MARK: - Turns

    private func sendWaitingQuestion() {
        guard let question = waiting else { return }
        // A cancelled answer is still winding down. Wait for it, unless its process is about to be replaced anyway.
        if turn != nil, session?.settings == question.settings { return }
        waiting = nil
        if isSessionFull, !question.isFollowUp { closeSession() }
        do {
            try openSession(question.settings)
            let isNewProcess = session?.turns == 0
            let line = try PlanInput.turn(
                images: question.images,
                prompt: question.prompt,
                history: isNewProcess ? question.history : []
            )
            session?.process.send(line)
            session?.turns += 1 + question.prompt.utf8.count / setup.limits.promptBytesPerTurn
            if !question.isFollowUp { session?.questions += 1 }
            turn = Turn(question: question)
            watch(question.id)
        } catch {
            question.reply.finish(throwing: error)
        }
    }

    /// Called when a reader goes away. That can be noticed late, after a newer question came in, so it must only ever
    /// touch its own question.
    private func cancel(question id: Int) {
        if waiting?.id == id { dropWaitingQuestion() }
        if turn?.question.id == id { interruptTurn() }
    }

    private func receive(_ event: PlanEvent, _ tokens: TokenNews?, from sessionID: Int) {
        guard session?.id == sessionID else { return }
        if case .limitReached(let date) = event { limitResetsAt = date }
        guard let current = turn else { return }
        turn?.lastSignAt = .now
        if let tokens { current.question.meter?.hear(tokens) }
        if let cancellation = current.cancellation { return windDown(cancellation, event) }

        switch event {
        case .started(billsAPIKey: true): fail(with: .billsAPIKey)
        // Claude Code lost the connection and asks again. Part of the first attempt may have been spoken already.
        case .answerStarted: if !current.text.isEmpty { fail(with: Self.connectionLost) }
        case .text(let words): append(words)
        case .problem(let problem): turn?.problem = problem
        case .unreadable: fail(with: .other("Part of the reply could not be read."))
        case .finished(let end): finish(current, end)
        case .started, .limitReached, .interruptReceived, .ignored: break
        }
    }

    /// Waits for both the receipt and the end of the turn, which can arrive in either order.
    private func windDown(_ cancellation: Cancellation, _ event: PlanEvent) {
        var progress = cancellation
        switch event {
        case .interruptReceived(id: cancellation.requestID): progress.hasReceipt = true
        case .finished: progress.hasEnded = true
        default: return
        }
        turn?.cancellation = progress
        guard progress.hasReceipt, progress.hasEnded else { return }
        endTurn()
    }

    private func append(_ words: String) {
        turn?.text += words
        guard let current = turn else { return }
        guard current.text.utf8.count <= setup.limits.replyBytes else { return fail(with: .other("It was too long.")) }
        current.question.reply.yield(words)
    }

    private func finish(_ current: Turn, _ end: PlanTurnEnd) {
        switch end {
        case .answered(let last):
            // After a failure in the middle, Claude Code can also fetch the answer again without streaming it.
            guard let rest = current.rest(before: last) else { return fail(with: Self.connectionLost) }
            guard (current.text + rest).contains(where: { !$0.isWhitespace }) else { return fail(with: .emptyReply) }
            if !rest.isEmpty { current.question.reply.yield(rest) }
            current.question.reply.finish()
            endTurn()
        case .interrupted: fail(with: .stopped)
        case .failed(let status): fail(with: dated(current.reason(status)))
        }
    }

    /// Ends the answer with an error and drops the process.
    private func fail(with error: PlanError) {
        turn?.question.reply.finish(throwing: error)
        closeSession()
        sendWaitingQuestion()
    }

    private func endTurn() {
        watchdog?.cancel()
        turn = nil
        sendWaitingQuestion()
    }

    /// It is replaced between two questions and never within one, because a new process would not know the pictures so far.
    private var isSessionFull: Bool {
        guard let session else { return false }
        return session.questions >= setup.limits.questionsPerProcess || session.turns >= setup.limits.turnsPerProcess
    }

    /// Nothing more belongs to the last question, so a full process makes way now, and the next question finds a new one ready. If this
    /// comes too early, because held hints still arrive, the next question sees to it.
    func answerEnded() {
        guard turn == nil, waiting == nil, isSessionFull, let old = session else { return }
        closeSession()
        // A failure here is not lost: the next question tries again and reports it.
        try? openSession(old.settings)
    }

    /// The reset time arrives in its own event, and only when it changes.
    private func dated(_ error: PlanError) -> PlanError {
        guard error == .usageLimit(resetsAt: nil), let date = limitResetsAt, date > .now else { return error }
        return .usageLimit(resetsAt: date)
    }

    private func nextID() -> Int {
        lastID += 1
        return lastID
    }

    // MARK: - Time limits

    private func watch(_ questionID: Int) {
        watchdog?.cancel()
        watchdog = Task { [weak self] in
            while let left = await self?.timeLeft(for: questionID) {
                do { try await Task.sleep(for: left) } catch { return }
            }
        }
    }

    /// Time until the next check, or nil when there is nothing left to watch.
    private func timeLeft(for questionID: Int) -> Duration? {
        guard !Task.isCancelled, let current = turn, current.question.id == questionID else { return nil }
        let limits = setup.limits
        let deadline = current.cancellation.map { $0.at + limits.windDown }
            ?? min(current.lastSignAt + limits.silence, current.startedAt + limits.answer)
        let left = ContinuousClock.now.duration(to: deadline)
        guard left <= .zero else { return left }
        fail(with: .timedOut)
        return nil
    }
}
