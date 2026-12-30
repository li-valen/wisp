import HeadStartCore

/// Plays one reply: its words go to the stage as they arrive, and its steps are carried out in order while Claude is still
/// writing the next ones.
@MainActor
final class ReplyPlayer {
    private let brain: any HandsBrain
    private let stage: any HandsStage
    private let runner: StepRunner
    private let stepLimit: Int
    private let mark: StepMark
    /// Without it, steps are left out: this answer must only talk and draw.
    private let canAct: Bool
    /// Knows whether a step may come from a page that Claude has read. Nil without any pages.
    private let reading: TaskReading?
    /// Looks for the next turn while this one ends.
    private let overlap: TurnOverlap<ScreenLook>?
    private let ending: ReplyEnding
    /// The reply as far as it was read.
    private(set) var text = ""
    private var stepsRead = 0
    /// What the steps of the reply are, in their order.
    private(set) var commands: [HandCommand] = []
    private var stepsDone = 0
    private var failure: HandsFailure?
    /// Whether more of the reply counts. Once it does not, nothing more of it is spoken.
    private var isOpen = true
    private var isBroken = false
    /// They have said something, so nothing more of it counts.
    private var isBrokenOff = false
    private var queue: AsyncStream<HandsPiece>.Continuation?
    /// What Claude wants to read. The next turn brings it.
    private(set) var wish: PageWish?
    private var hasAskedToRead = false
    /// Whether it ended before any step, because the person uses the window.
    private(set) var isDisturbed = false
    /// How its reflex went, if there was one.
    private(set) var reflex: ReflexReport?

    /// Keeps an excuse from being heard. Nil if none may be held back.
    private var net: AnswerNet?
    /// Whether the reply was one, and nobody has heard it.
    private(set) var isExcuse = false

    init(
        brain: any HandsBrain, stage: any HandsStage, runner: StepRunner, stepLimit: Int, mark: StepMark, canAct: Bool = true,
        reading: TaskReading? = nil, overlap: TurnOverlap<ScreenLook>? = nil, ending: ReplyEnding, net: AnswerNet? = nil
    ) {
        (self.ending, self.net) = (ending, net)
        self.reading = reading
        self.overlap = overlap
        self.brain = brain
        self.mark = mark
        self.canAct = canAct
        self.stage = stage
        self.runner = runner
        self.stepLimit = stepLimit
    }

    var hasFailed: Bool { failure.map { !$0.isTheirWish } ?? false }
    /// Whether they spoke before anything of it was there.
    var isUnheard: Bool { isBrokenOff && text.allSatisfy(\.isWhitespace) }
    /// Whether nothing at all was done on the Mac.
    var hasOnlyRead: Bool { wish != nil && stepsDone == 1 }

    /// How each step went, for the next turn.
    var results: [StepResult] {
        (1...max(stepsRead, 1)).prefix(stepsRead).map { number in
            if number <= stepsDone { return StepResult(number: number, status: .ok) }
            guard let failure, number == stepsDone + 1 else { return StepResult(number: number, status: .notRun) }
            return StepResult(number: number, status: .failed(failure))
        }
    }

    /// Returns how the task ended, or nil when Claude has to see the screen again.
    func play(_ turn: HandsTurn) async throws -> HandsOutcome? {
        guard !isBrokenOff else { return nil }
        if turn.mayReflex || turn.solving != nil { runner.parts.reflexes.getReady(for: turn.look) }
        let (steps, queue) = AsyncStream.makeStream(of: HandsPiece.self)
        self.queue = queue
        async let reading: Void = readReply(to: turn, into: queue)
        let outcome = try await carryOut(steps, of: turn)
        if stepsDone < stepsRead { ending.breaksOff() }
        if isBroken, !isBrokenOff { try await reading }
        // If it is still reading, a step failed. Returning cancels it, which ends the question, and waits until it is over.
        return outcome ?? (stage.isHoldingBack ? .answered : nil)
    }

    /// They have said something to the task. A step that is under way is finished, or stops where a text can.
    func breaksOff() {
        isBrokenOff = true
        queue?.finish()
    }

    // MARK: - Reading

    /// Nothing else holds on to the stream, so returning early drops it, and Claude stops writing.
    private func readReply(to turn: HandsTurn, into queue: AsyncStream<HandsPiece>.Continuation) async throws {
        defer { queue.finish() }
        var splitter = HandsSplitter(mark: mark)
        do {
            for try await chunk in try await brain.reply(to: turn) {
                // What had already arrived is still handed out after a stop.
                try Task.checkCancellation()
                guard !isBrokenOff else { return }
                text += chunk
                guard take(splitter.feed(chunk), into: queue) else { return }
            }
            // A cancelled stream ends quietly, so without this a cut-off line would count as complete.
            try Task.checkCancellation()
            if !isBrokenOff, take(splitter.finish(), into: queue) {
                hearTheRest()
                close()
            }
        } catch is ReplyCutOff {
            if !isBrokenOff, take(splitter.cut(), into: queue) {
                release()
                close()
            }
        } catch {
            // After a stop the words of the next answer may be on their way already.
            if !Task.isCancelled, !isBrokenOff { release() }
            isBroken = true
            throw error
        }
    }

    /// False once nothing more of the reply counts.
    private func take(_ pieces: [HandsPiece], into queue: AsyncStream<HandsPiece>.Continuation) -> Bool {
        for piece in pieces {
            // Claude has not seen what it asked for, so nothing that it goes on to say or do counts.
            if hasAskedToRead {
                if piece.isBlank { continue }
                close()
                return false
            }
            if case let .text(words) = piece {
                hear(words)
                continue
            }
            release()
            hasAskedToRead = piece.isReading
            guard canAct || hasAskedToRead else { continue }
            stepsRead += 1
            if case let .step(step) = piece { commands.append(step.command) }
            // "done" does nothing on the Mac, and refusing it would only cost another turn.
            let isWithinLimit = stepsRead <= stepLimit || piece.isDone
            ending.reads(piece, counts: isWithinLimit)
            if isWithinLimit { queue.yield(piece) }
            guard isWithinLimit, !piece.endsReply else {
                close()
                return false
            }
        }
        return true
    }

    private func hear(_ words: String) {
        let words = net == nil ? words : net?.take(words) ?? ""
        if !words.isEmpty { stage.hear(words) } else if let held = net?.heldBack, !held.isEmpty { stage.holdsBack(held) }
    }

    /// What was held back counts after all.
    private func release() {
        if let words = net?.release(), !words.isEmpty { stage.hear(words) }
    }

    /// All of the reply is here.
    private func hearTheRest() {
        guard net != nil else { return }
        guard let words = net?.end() else {
            stage.holdsBack(nil)
            return isExcuse = true
        }
        if !words.isEmpty { stage.hear(words) }
    }

    private func close() {
        guard isOpen else { return }
        isOpen = false
        overlap?.replyEnded()
        stage.replyEnded()
    }

    // MARK: - Acting

    private func carryOut(_ steps: AsyncStream<HandsPiece>, of turn: HandsTurn) async throws -> HandsOutcome? {
        do { return try await goThrough(steps, of: turn) } catch is TheySpoke {
            close()
            return nil
        }
    }

    private func goThrough(_ steps: AsyncStream<HandsPiece>, of turn: HandsTurn) async throws -> HandsOutcome? {
        var arriving = steps.makeAsyncIterator()
        while let piece = await ending.next({ await arriving.next() }) {
            if isBrokenOff { throw TheySpoke() }
            // The connection failed halfway, so it is not known what the steps still waiting would have been part of.
            if isBroken { return nil }
            // What was opened is not there yet, so this step would hit what was there before.
            if runner.needsLook, !piece.standsAlone {
                close()
                return nil
            }
            if case let .read(wish) = piece {
                self.wish = wish
                stepsDone += 1
                continue  // the last one that counts, but the reply still has to end
            }
            if case let .reflex(order) = piece {
                // Whether the reply is still open says nothing: Claude has mostly ended it long before the program is over.
                switch try await run(order, of: turn) {
                case .goesOn: continue
                case let .ends(outcome): return outcome
                }
            }
            if case let .solver(order) = piece {
                guard turn.solving != nil, reading?.mayReflex(asks: runner.settings.askBeforeRisky) ?? true else { return fail(.reflex) }
                runner.parts.reflexes.tryOut(order)
                stepsDone += 1
                overlap?.stepLanded(isLast: stepsDone == stepsRead)
                continue
            }
            guard case let .step(step) = piece else { return fail(.unreadable) }
            if case let .done(sentence) = step.command {
                return try await runner.hasLostWhatItTyped() ? fail(.notFilledIn) : finish(saying: sentence)
            }
            if case let .ends(outcome) = try await run(step) { return outcome }
        }
        try Task.checkCancellation()
        if isBrokenOff { throw TheySpoke() }
        if ending.isWait {
            stepsDone += 1
            overlap?.stepLanded(isLast: true)
        }
        return stepsRead == 0 && !isExcuse ? .answered : nil
    }

    private enum After {
        /// With whatever stands behind it in the reply.
        case goesOn
        /// The task with an outcome, or only the reply, and Claude looks again.
        case ends(HandsOutcome?)
    }

    private func run(_ step: HandStep) async throws -> After {
        let asks = runner.settings.askBeforeRisky, leave = reading?.leave(for: step.command, asks: asks) ?? .free
        guard leave != .refused else { return .ends(fail(.onlyAsked)) }
        guard leave != .strange else { return .ends(fail(.strangeAddress)) }
        var hasAsked = false
        do {
            // The person has done something in the window of the task.
            if !step.command.standsAlone, try await mustLook() {
                close()
                return .ends(nil)
            }
            overlap?.stepBegins()
            hasAsked = try await runner.run(step, after: leave, isOnlyAsked: reading?.isOnlyAsked(asks: asks) ?? false) { [reading] in reading?.onlyLooks($0, in: $1) ?? false }
        } catch let refusal as StepRunner.CannotStart {
            throw refusal.reason
        } catch let look as StepRunner.HasToLook {
            isDisturbed = look.isTheirDoing && stepsDone == 0
            close()
            return .ends(nil)
        } catch {
            guard let failure = HandsFailure(stepError: error) else { throw error }
            return .ends(fail(failure))
        }
        stepsDone += 1
        if hasAsked { reading?.wasAllowed() }
        try await runner.settle(.after(step.command))
        overlap?.stepLanded(isLast: stepsDone == stepsRead)
        return .goesOn
    }

    private func run(_ order: ReflexOrder, of turn: HandsTurn) async throws -> After {
        // A program can come from a page as any other step can. And only one for each reply: Claude has to see what came of it.
        guard reading?.mayReflex(asks: runner.settings.askBeforeRisky) ?? true else { return .ends(fail(.onlyAsked)) }
        guard reflex == nil else {
            close()
            return .ends(nil)
        }
        overlap?.stepBegins()
        let report: ReflexReport
        do { report = try await runner.run(order, mayRun: turn.mayReflex || turn.solving != nil, on: turn.look) } catch let refusal as StepRunner.CannotStart {
            throw refusal.reason
        } catch let look as StepRunner.HasToLook {
            isDisturbed = look.isTheirDoing && stepsDone == 0
            close()
            return .ends(nil)
        }
        reflex = report
        switch report.end {
        case .refused, .broken: return .ends(fail(.reflex))
        case let .finished(say?):
            stepsDone += 1
            close()
            return .ends(try finish(saying: say))
        case .finished, .quiet, .timeIsUp, .theySpoke, .stopped:
            stepsDone += 1
            overlap?.stepLanded(isLast: stepsDone == stepsRead)
            return .goesOn
        }
    }

    private func mustLook() async throws -> Bool {
        if runner.needsLook { return true }
        if try await runner.makeRoom(), stepsDone == 0 { isDisturbed = true }
        return runner.needsLook
    }

    private func fail(_ reason: HandsFailure) -> HandsOutcome? {
        failure = reason
        if !reason.isTheirWish { stage.stepFailed(reason) }
        close()
        return nil
    }

    private func finish(saying sentence: String) throws -> HandsOutcome {
        try runner.checkGate()
        // `replyEnded` came before this, so the sentence only needs an end to be a line of its own.
        if !sentence.isEmpty { stage.hear(sentence + "\n") }
        return .done(sentence)
    }
}

private extension HandsPiece {
    /// Whatever comes after "done" is ignored, and after a line that makes no sense nothing runs anyway.
    var endsReply: Bool {
        switch self {
        case .text, .read, .reflex: return false
        case .unreadable: return true
        case .solver: return false
        case .step: return isDone
        }
    }

    var isReading: Bool { if case .read = self { true } else { false } }

    var isBlank: Bool {
        if case let .text(words) = self { return words.allSatisfy(\.isWhitespace) }
        return false
    }

    /// Whether it makes no difference to it what is on the screen.
    var standsAlone: Bool {
        switch self {
        case .text, .read, .reflex: return false
        case .unreadable, .solver: return true
        case let .step(step): return step.command.standsAlone
        }
    }

    var isDone: Bool {
        if case let .step(step) = self, case .done = step.command { return true }
        return false
    }
}

extension HandsFailure {
    /// What Claude is told about an error from a step. Nil if it is not about the step, such as a stop.
    init?(stepError error: Error) {
        switch error {
        case let failure as HandsFailure: self = failure
        case is NeedsHands: self = .onlyInFront
        case AccessError.gone: self = .gone
        case AccessError.busy: self = .notAnswering
        case AccessError.notAllowed: self = .system("macOS does not let Wisp control apps")
        case AccessError.unsupported: self = .system("it cannot do that")
        case let AccessError.other(code): self = .system("macOS said no, error \(code)")
        default: return nil
        }
    }
}
