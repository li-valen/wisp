/// Lets Wisp start before the user has finished talking: gets everything ready while the keys are down, and asks Claude early
/// once the words have rested. `HeadStartMachine` decides, this carries it out.
///
/// Call `pressed()`, `heard(_:)` with every live transcript, `voice(isTalking:)`, `released()`, and then `answer(to:)` with
/// the final one. Call `drop()` whenever the hold ends in another way. Switched off, it only opens the connection and finds the
/// displays before the release, as Wisp does anyway.
@MainActor
public final class HeadStart<Work: HeadStartWork> {
    public typealias Look = Work.Look

    /// The latest look of the hold. The one before it is of no use any more, except to a guess, which has it itself.
    private struct Looking {
        let number: Int
        let task: Task<Look, Error>
        var look: Look?
    }

    /// The counters. Save them whenever `onRecord` is called.
    public private(set) var record: GuessRecord
    public var onRecord: ((GuessRecord) -> Void)?
    public var onTrouble: ((HeadStartTrouble) -> Void)?

    private let work: Work
    private let clock: any HeadStartClock
    private var machine: HeadStartMachine
    private var looking: Looking?
    private var guesses: [Int: RunningGuess<Look>] = [:]
    /// How the guesses of this hold went.
    private var outcomes: [GuessOutcome] = []
    private var opening: Task<Void, Never>?
    private var waking: Task<Void, Never>?
    /// Whether this hold goes without a guess because too many were wrong.
    private var isResting = false
    /// The latest news about the voice in this hold.
    private var isTalking: Bool?
    /// The count of key presses when the hold began.
    private var keyPresses: UInt32 = 0

    var looksInMemory: Int { looking?.look == nil ? 0 : 1 }

    public init(
        work: Work, clock: any HeadStartClock = SystemClock(), settings: HeadStartSettings = .standard,
        record: GuessRecord = GuessRecord()
    ) {
        self.work = work
        self.clock = clock
        self.record = record
        machine = HeadStartMachine(settings: settings)
    }

    /// The setting. Switching it off takes back a guess and an app that are under way.
    public var isOn: Bool {
        get { machine.settings.isOn }
        set {
            guard newValue != isOn else { return }
            stopOpening()
            let next = machine.switched(on: newValue)
            follow(next.machine, next.effects)
        }
    }

    // MARK: - The hold

    /// The keys went down.
    public func pressed() {
        drop()
        let canGuess = work.canGuess
        isTalking = nil
        isResting = isOn && canGuess && !record.mayGuess
        keyPresses = work.keyPresses
        let start = HoldStart(mark: work.mark(), mayGuess: canGuess && record.mayGuess, apps: isOn ? work.apps : [])
        follow(.pressed(start))
    }

    /// The live transcript changed. Hand in all of it, not only what is new. Go on after the release until the final one is
    /// there: the last words often come then, and Claude can be asked as soon as they have rested.
    public func heard(_ transcript: String) { note(.heard(transcript)) }

    /// Whether the user can be heard talking right now. Call it whenever that may have changed, as often as you like. It keeps
    /// guesses from going out between two words.
    public func voice(isTalking: Bool) {
        guard isTalking != self.isTalking else { return }
        self.isTalking = isTalking
        note(.voice(isTalking: isTalking))
    }

    /// The keys are up. Call it at once, and not when the final transcript is there: what is on the screen now is what the
    /// question is about.
    public func released() { follow(.released(work.mark())) }

    /// The hold was no question, or everything has to stop. Takes back whatever is under way and forgets it. A question that
    /// `answer(to:)` is already working on is not part of the hold any more: cancel the task that asked.
    public func drop() {
        stopOpening()
        follow(.dropped)
        forgetLook()
        judge(takeOutcomes())
    }

    // MARK: - The answer

    /// Ends the hold with the final transcript. Call `drop()` instead if it has no words. Throws whatever kept Wisp from looking
    /// at the screen, and `CancellationError` only if the calling task was cancelled.
    public func answer(to words: String) async throws -> HeadStartAnswer<Look> {
        switch try await settle(on: words) {
        case .early(let guess): return .early(EarlyAnswer(words: guess.words, look: guess.look, pieces: guess.pieces()))
        case .fresh(let look): return .fresh(look)
        }
    }

    /// Looks at the screen for a question without a hold, such as one that was typed.
    public func lookNow() async throws -> Look {
        try Task.checkCancellation()
        work.findDisplays()
        return try await handingOver(try await work.look(isFirst: true))
    }

    package func settle(on words: String) async throws -> Settled<Look> {
        try Task.checkCancellation()
        if machine.isHolding, !machine.isReleased { released() }
        let (next, decision, effects) = machine.deciding(words)
        follow(next, effects)
        guard let decision, let looking else {
            // Without a hold the question is late, but it is still a question.
            drop()
            return .fresh(try await lookNow())
        }
        // From here on all of this belongs to the answer. The next hold must not end it.
        let guess = decision.guess.flatMap { guesses.removeValue(forKey: $0) }
        let earlier = takeOutcomes()
        self.looking = nil
        if isResting { save(record.afterQuestionWithoutGuess()) }
        let settled: Settled<Look>
        if let guess {
            settled = try await settle(guess, against: looking, after: earlier)
        } else {
            judge(earlier)
            settled = .fresh(try await handingOver(try await value(of: looking.task)))
        }
        // By then the keys may be down for something else.
        if let app = decision.app, !machine.isHolding { bringForward(app, number: nil) }
        return settled
    }

    /// The words of this guess were right. What changes on the screen by itself leaves no mark, so the picture from the release
    /// has to look like the one that Claude got.
    private func settle(
        _ guess: RunningGuess<Look>, against looking: Looking, after earlier: [GuessOutcome]
    ) async throws -> Settled<Look> {
        do {
            let look = try await value(of: looking.task)
            let isSame = guess.lookNumber == looking.number ? true : await work.showsSame(guess.look, look)
            let outcome = isLost(guess) ? GuessOutcome.failed : isSame ? .right : .screenChanged
            let chosen = try await handingOver(outcome == .right ? guess.look : look)
            end(guess, outcome)
            judge(earlier + [outcome])
            return outcome == .right ? .early(guess) : .fresh(chosen)
        } catch {
            let outcome = Task.isCancelled ? GuessOutcome.abandoned : .screenChanged
            end(guess, outcome)
            judge(earlier + [outcome])
            throw error
        }
    }

    /// Whether the request broke off before the answer was handed over, so that it has to be asked again.
    private func isLost(_ guess: RunningGuess<Look>) -> Bool {
        guess.reply.failure.map { work.meaning(of: $0) != .answer } ?? false
    }

    private func value(of task: Task<Look, Error>) async throws -> Look {
        let look = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        try Task.checkCancellation()
        return look
    }

    /// Claude's answer is about this look, so from now on places and elements in it mean the ones of this look.
    private func handingOver(_ look: Look) async throws -> Look {
        try Task.checkCancellation()
        await work.adopt(look)
        try Task.checkCancellation()
        return look
    }

    // MARK: - Following the machine

    /// News from the hold. If another key went down, it is another app's shortcut. Whoever watches the keys says so a moment
    /// later, and until then nothing may be sent or opened.
    private func note(_ event: HeadStartMachine.Event) {
        let isShortcut = machine.isHolding && !machine.isReleased && work.keyPresses != keyPresses
        if isShortcut { drop() } else { follow(event) }
    }

    private func follow(_ event: HeadStartMachine.Event) {
        let next = machine.handling(event, at: clock.now)
        follow(next.machine, next.effects)
    }

    private func follow(_ next: HeadStartMachine, _ effects: [HeadStartMachine.Effect]) {
        machine = next
        effects.forEach(carryOut)
        setAlarm()
    }

    private func setAlarm() {
        waking?.cancel()
        waking = machine.wakesAt(after: clock.now).map { moment in
            Task { [weak self, clock] in
                // Cancelled means that something else happened first, and that has set a new alarm.
                do { try await clock.sleep(until: moment) } catch { return }
                guard let self, !Task.isCancelled else { return }
                self.note(.woke(self.work.mark()))
            }
        }
    }

    private func carryOut(_ effect: HeadStartMachine.Effect) {
        switch effect {
        case .openConnection: work.openConnection()
        case .findDisplays: work.findDisplays()
        case .warmVoice: work.warmVoice()
        case let .look(number, isFirst): look(number, isFirst: isFirst)
        case let .bringForward(number, app): bringForward(app, number: number)
        case let .guess(number, words, look): guess(number, words: words, look: look)
        case let .settle(number, outcome):
            outcomes += [outcome]
            end(guesses.removeValue(forKey: number), outcome)
        }
    }

    private func look(_ number: Int, isFirst: Bool) {
        forgetLook()
        let task = Task { [work] in
            do {
                // It may be out of date before it began.
                try Task.checkCancellation()
                let look = try await work.look(isFirst: isFirst)
                try Task.checkCancellation()
                // Otherwise an answer waits for it, and has taken it.
                if looking?.number == number {
                    looking?.look = look
                    note(.looked(number, work.mark()))
                }
                return look
            } catch {
                if looking?.number == number, !Task.isCancelled {
                    // From the release on, `answer(to:)` throws it.
                    if !machine.isReleased { onTrouble?(.look(error)) }
                    note(.lookFailed(number))
                }
                throw error
            }
        }
        looking = Looking(number: number, task: task)
    }

    /// Without a number it belongs to a hold that is over, and nobody waits for it.
    private func bringForward(_ app: AppName, number: Int?) {
        stopOpening()
        opening = Task { [work] in
            do {
                try await work.bringForward(app)
                guard !Task.isCancelled, let number else { return }
                note(.appIsFront(number, work.mark()))
            } catch {
                guard !Task.isCancelled else { return }
                onTrouble?(.app(error))
                if let number { note(.appFailed(number)) }
            }
        }
    }

    private func guess(_ number: Int, words: String, look lookNumber: Int) {
        guard let looking, looking.number == lookNumber, let look = looking.look else {
            return follow(.guessFailed(number, isTurnedAway: false))
        }
        let reply = HeldReply()
        let task = Task { [work] in
            do {
                try await work.ask(words, with: look) { reply.hear($0) }
                reply.end(nil)
            } catch {
                reply.end(error)
                let meaning = work.meaning(of: error)
                // Not in the list: it was taken back, or it is being handed over. Claude's no is an answer like any other.
                guard guesses[number] != nil, meaning != .answer else { return }
                onTrouble?(.guess(error))
                note(.guessFailed(number, isTurnedAway: meaning == .turnedAway))
            }
        }
        guesses[number] = RunningGuess(words: words, look: look, lookNumber: lookNumber, reply: reply, task: task)
    }

    // MARK: - Ending things

    /// Counts it. Unless it was right, it is stopped, and nobody ever sees it.
    private func end(_ guess: RunningGuess<Look>?, _ outcome: GuessOutcome) {
        // A request that failed was not answered, so only what the API has counted is taken for spent.
        let estimate = outcome.isFailure ? 0 : guess.map { work.estimatedTokens(for: $0.words, with: $0.look) } ?? 0
        save(record.adding(outcome, spent: guess?.reply.spent(estimatedInput: estimate) ?? .none))
        guard outcome != .right else { return }
        guess?.reply.discard()
        guess?.task.cancel()
    }

    private func takeOutcomes() -> [GuessOutcome] {
        defer { outcomes = [] }
        return outcomes
    }

    private func judge(_ outcomes: [GuessOutcome]) {
        if !outcomes.isEmpty { save(record.judging(outcomes)) }
    }

    private func save(_ next: GuessRecord) {
        record = next
        onRecord?(next)
    }

    private func forgetLook() {
        looking?.task.cancel()
        looking = nil
    }

    private func stopOpening() {
        opening?.cancel()
        opening = nil
    }
}
