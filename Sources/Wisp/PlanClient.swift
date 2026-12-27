import Foundation
import WispCore

/// Answers questions through the user's own Claude plan, by keeping one official `claude` process ready.
///
/// The process remembers the conversation. Every question also brings the earlier exchanges along as text, but only the
/// first question to a new process passes them on. At most one question is with the process at a time, and the next is only sent once the previous one has
/// ended for good, so a cancelled answer can never run into a new one.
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
        var isRetry = false
    }

    private struct Session {
        let id: Int
        let settings: Settings
        let process: PlanProcess
        var questions = 0
    }

    private struct Turn {
        let question: Question
        let startedAt = ContinuousClock.now
        var lastSignAt = ContinuousClock.now
        var text = ""
        var problem: PlanError?
        var cancellation: Cancellation?
    }

    private struct Cancellation {
        let requestID: String
        let at = ContinuousClock.now
        var hasReceipt = false
        var hasEnded = false
    }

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
        try openSession(Settings(model: model, system: system))
    }

    /// Asks a question and hands back the answer as it is written. A question still in progress is cancelled first.
    /// `history` is the conversation so far, for a process that has not heard it.
    func ask(
        images: [ScreenImage],
        prompt: String,
        history: [Exchange] = [],
        model: ClaudeModel,
        system: String
    ) -> AsyncThrowingStream<String, Error> {
        cancel()
        let (stream, reply) = AsyncThrowingStream<String, Error>.makeStream()
        let settings = Settings(model: model, system: system)
        let question = Question(
            id: nextID(), images: images, prompt: prompt, history: history, settings: settings, reply: reply
        )
        reply.onTermination = { [weak self] reason in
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
        guard let old = session, old.questions > 0 else { return }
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
                await self?.receive(PlanOutput.parse(line), from: id)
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
        waiting = question
    }

    // MARK: - Turns

    private func sendWaitingQuestion() {
        guard let question = waiting else { return }
        // A cancelled answer is still winding down. Wait for it, unless its process is about to be replaced anyway.
        if turn != nil, session?.settings == question.settings { return }
        waiting = nil
        do {
            try openSession(question.settings)
            let isNewProcess = session?.questions == 0
            let line = try PlanInput.turn(
                images: question.images,
                prompt: question.prompt,
                history: isNewProcess ? question.history : []
            )
            session?.process.send(line)
            session?.questions += 1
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

    private func receive(_ event: PlanEvent, from sessionID: Int) {
        guard session?.id == sessionID else { return }
        if case .limitReached(let date) = event { limitResetsAt = date }
        guard let current = turn else { return }
        turn?.lastSignAt = .now
        if let cancellation = current.cancellation { return windDown(cancellation, event) }

        switch event {
        case .started(billsAPIKey: true): fail(with: .billsAPIKey)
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
        case .answered(let whole):
            let text = current.text.isEmpty ? whole : current.text
            guard text.contains(where: { !$0.isWhitespace }) else {
                current.question.reply.finish(throwing: PlanError.emptyReply)
                break
            }
            if current.text.isEmpty { current.question.reply.yield(whole) }
            current.question.reply.finish()
        case .interrupted:
            current.question.reply.finish(throwing: PlanError.stopped)
        case .failed(let reason):
            let error = dated(current.problem ?? reason)
            // The process may keep using the sign-in it started with, and would remember a declined question that the
            // app has forgotten. So the next question gets a new one.
            if error == .signedOut || error == .refused { return fail(with: error) }
            current.question.reply.finish(throwing: error)
        }
        endTurn()
    }

    /// Ends the answer with an error and drops the process, because its state is unknown or no use.
    private func fail(with error: PlanError) {
        turn?.question.reply.finish(throwing: error)
        closeSession()
        sendWaitingQuestion()
    }

    private func endTurn() {
        watchdog?.cancel()
        turn = nil
        renewSessionIfFull()
        sendWaitingQuestion()
    }

    private func renewSessionIfFull() {
        guard let old = session, old.questions >= setup.limits.questionsPerProcess else { return }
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

// MARK: - Sign-in check

extension PlanClient {
    /// Asks the command itself. Wisp never looks at the sign-in.
    static func status(_ setup: PlanSetup = .standard) async -> PlanStatus {
        do {
            let process = try PlanProcess(setup: setup, arguments: PlanCommand.statusArguments)
            let timeout = Task {
                try await Task.sleep(for: setup.limits.status)
                process.stop()
            }
            defer { timeout.cancel() }
            var output = Data()
            for await line in process.lines { output += line }
            await process.waitForExit()
            return PlanStatus.from(output: output)
        } catch PlanError.missingCLI {
            return .missingCLI
        } catch {
            return .unknown(error.localizedDescription)
        }
    }
}
