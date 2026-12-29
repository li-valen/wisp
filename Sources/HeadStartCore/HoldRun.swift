/// One press of the keys at work, from going down to the answer: carries out what the rules decide. Every press gets one of its
/// own, because the question before may still be waiting for its last words when the keys go down again.
@MainActor
final class HoldRun<Work: HeadStartWork> {
    typealias Look = Work.Look

    /// Where the counters are kept, and who hears of trouble.
    struct Reports {
        let count: @MainActor ((GuessRecord) -> GuessRecord) -> Void
        let trouble: @MainActor (HeadStartTrouble) -> Void
    }

    /// The latest look of the hold. The one before it is of no use any more, except to a guess, which has it itself.
    private struct Looking {
        let number: Int
        let task: Task<Look, Error>
        var look: Look?
    }

    typealias Taking = @MainActor () async throws -> Look

    private let work: Work
    private let clock: any HeadStartClock
    private let reports: Reports
    private var machine: HeadStartMachine
    private var looking: Looking?
    private var guesses: [Int: RunningGuess<Work>] = [:]
    /// How a guess of this hold went, and whether it only went out once the keys were up.
    private struct Try {
        let outcome: GuessOutcome, isLate: Bool
    }
    private var tries: [Try] = []
    private var lateGuesses: Set<Int> = []
    private var opening: (number: Int?, task: Task<Void, Never>)?
    /// Named clearly in the final words, and not on its way yet.
    private var appToOpen: AppName?
    private var waking: Task<Void, Never>?
    /// The look that the app takes at the release anyway. Only set while the release is handled.
    private var takingAtRelease: Taking?
    /// Whether the apps were asked for.
    private var hasApps = false
    /// The latest news about the voice.
    private var isTalking: Bool?
    /// Whether this hold goes without a guess because too many were wrong.
    private let isResting: (early: Bool, late: Bool)
    /// The count of key presses when the hold began.
    private let keyPresses: UInt32

    var hasLookInMemory: Bool { looking?.look != nil }

    init(work: Work, clock: any HeadStartClock, settings: HeadStartSettings, record: GuessRecord, reports: Reports) {
        self.work = work
        self.clock = clock
        self.reports = reports
        machine = HeadStartMachine(settings: settings)
        keyPresses = work.keyPresses
        let canGuess = work.canGuess
        isResting = (canGuess && !record.mayGuess, canGuess && !record.mayGuessOnceReleased)
        follow(.pressed(HoldStart(
            mark: work.mark(), mayGuess: canGuess && record.mayGuess, mayGuessOnceReleased: canGuess && record.mayGuessOnceReleased,
            tellsSettled: work.tellsSettled
        )))
    }

    // MARK: - News

    func heard(_ transcript: String) {
        findApps(for: transcript)
        note(.heard(transcript, work.leave(for: transcript)))
    }

    func settled() { note(.settled) }
    var isAsked: Bool { machine.isAsked }

    /// Which apps there are takes a moment to find out, and hardly any question needs it.
    private func findApps(for words: String) {
        guard !hasApps, machine.isHolding, ClearlyNamedApp.isAsked(in: SpokenWords(words, language: machine.settings.language)) else { return }
        hasApps = true
        follow(.found(work.apps))
    }

    func voice(quietFor: Duration?) {
        let isTalking = quietFor == nil
        guard isTalking != self.isTalking else { return }
        self.isTalking = isTalking
        note(.voice(quietSince: quietFor.map { clock.now - $0 }))
    }

    func released(lookingWith look: Taking?) {
        takingAtRelease = look
        follow(.released(work.mark()))
        takingAtRelease = nil
    }

    /// Takes back whatever is under way and forgets it. A question that `settle(on:)` is working on has its look and its guess
    /// already, and only cancelling the task that asked ends it.
    func end() {
        cancelOpening()
        appToOpen = nil
        follow(.dropped)
        forgetLook()
        judge(takeTries())
    }

    /// News from the hold. If another key went down, it is another app's shortcut. Whoever watches the keys says so a moment
    /// later, and until then nothing may be sent or opened.
    private func note(_ event: HeadStartMachine.Event) {
        let isShortcut = machine.isHolding && !machine.isReleased && work.keyPresses != keyPresses
        if isShortcut { end() } else { follow(event) }
    }

    // MARK: - The answer

    /// What to answer with, now that the final words are there. Nil if the hold was dropped.
    func settle(on words: String) async throws -> Settled<Work>? {
        findApps(for: words)
        let (next, decision, effects) = machine.deciding(words, work.leave(for: words))
        follow(next, effects)
        guard let decision, let looking else { return nil }
        // From here on this belongs to the answer.
        let guess = decision.guess.flatMap { guesses.removeValue(forKey: $0) }
        let earlier = takeTries()
        (self.looking, appToOpen) = (nil, decision.app)
        if isResting.early { reports.count { $0.afterQuestionWithoutGuess() } }
        if isResting.late { reports.count { $0.afterQuestionWithoutGuess(onceReleased: true) } }
        if let guess { return try await settle(guess, against: looking, after: earlier) }
        judge(earlier)
        return .fresh(try await work.handingOver(try await value(of: looking.task)))
    }

    /// The words of this guess were right. What changes on the screen by itself leaves no mark, so the picture from the release
    /// has to look like the one that Claude got.
    private func settle(
        _ guess: RunningGuess<Work>, against looking: Looking, after earlier: [Try]
    ) async throws -> Settled<Work> {
        do {
            let look = try await value(of: looking.task)
            // Its question was still being put together, so nothing went out. That is no miss, and nobody paid for it.
            guard guess.reply.request != nil || isLost(guess) else {
                end(guess, .abandoned)
                judge(earlier)
                return .fresh(try await work.handingOver(look))
            }
            let isSame = await isStillRight(guess, now: look, isSameLook: guess.lookNumber == looking.number)
            let outcome = isLost(guess) ? GuessOutcome.failed : isSame ? .right : .screenChanged
            let chosen = try await work.handingOver(outcome == .right ? guess.look : look)
            end(guess, outcome)
            judge(earlier + [Try(outcome: outcome, isLate: lateGuesses.contains(guess.number))])
            return outcome == .right ? .early(guess) : .fresh(chosen)
        } catch {
            let outcome = Task.isCancelled ? GuessOutcome.abandoned : .screenChanged
            end(guess, outcome)
            judge(earlier + [Try(outcome: outcome, isLate: lateGuesses.contains(guess.number))])
            throw error
        }
    }

    /// Whether Claude would be asked just the same now, to the last word, and the pictures still show what is there.
    private func isStillRight(_ guess: RunningGuess<Work>, now: Look, isSameLook: Bool) async -> Bool {
        guard let asked = guess.reply.request else { return false }
        if !isSameLook, await !work.showsSame(guess.look, now) { return false }
        // What cannot be put together now cannot be compared. The question itself finds out why.
        do { return try await work.request(for: guess.words, with: guess.look, asOf: now) == asked } catch { return false }
    }

    /// Whether the request broke off before the answer was handed over, so that it has to be asked again.
    private func isLost(_ guess: RunningGuess<Work>) -> Bool {
        guess.reply.failure.map { work.meaning(of: $0) != .answer } ?? false
    }

    private func value(of task: Task<Look, Error>) async throws -> Look {
        let look = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
        try Task.checkCancellation()
        return look
    }

    // MARK: - Following the machine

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
        case .look(let number): look(number)
        case let .bringForward(number, app): bringForward(app, number: number)
        case let .guess(number, words, look): guess(number, words: words, look: look)
        case let .settle(number, outcome):
            let guess = guesses.removeValue(forKey: number)
            if guess?.isUnsent != true || outcome.isFailure { tries += [Try(outcome: outcome, isLate: lateGuesses.contains(number))] }
            end(guess, outcome)
        }
    }

    private func look(_ number: Int) {
        forgetLook()
        let taking = takingAtRelease ?? { [work] in try await work.look() }
        let task = Task { [work] in
            do {
                // It may be out of date before it began.
                try Task.checkCancellation()
                let look = try await taking()
                try Task.checkCancellation()
                // Otherwise an answer waits for it, and has taken it.
                if looking?.number == number {
                    looking?.look = look
                    note(.looked(number, work.mark()))
                }
                return look
            } catch {
                if looking?.number == number, !Task.isCancelled {
                    // From the release on, the answer throws it.
                    if !machine.isReleased { reports.trouble(.look(error)) }
                    note(.lookFailed(number))
                }
                throw error
            }
        }
        looking = Looking(number: number, task: task)
    }

    private func guess(_ number: Int, words: String, look lookNumber: Int) {
        guard let looking, looking.number == lookNumber, let look = looking.look else {
            return follow(.guessFailed(number, isTurnedAway: false))
        }
        if machine.isReleased { lateGuesses.insert(number) }
        work.willAsk(words)
        let reply = HeldReply<Work.Request>()
        let task = Task { [work] in
            do {
                let request = try await work.request(for: words, with: look, asOf: look)
                try Task.checkCancellation()
                reply.request = request
                try await work.ask(request) { reply.hear($0) }
                reply.end(nil)
            } catch {
                reply.end(error)
                let meaning = work.meaning(of: error)
                // Not in the list: it was taken back, or it is being handed over. Claude's no is an answer like any other.
                guard guesses[number] != nil, meaning != .answer else { return }
                reports.trouble(.guess(error))
                note(.guessFailed(number, isTurnedAway: meaning == .turnedAway))
            }
        }
        guesses[number] = RunningGuess<Work>(number: number, words: words, look: look, lookNumber: lookNumber, reply: reply, task: task)
    }

    // MARK: - Opening an app

    /// Opens the app that only the final words made clear.
    func openNamedApp() {
        guard let app = appToOpen else { return }
        appToOpen = nil
        bringForward(app, number: nil)
    }

    /// Without a number nobody waits for it.
    private func bringForward(_ app: AppName, number: Int?) {
        let task = Task { [work] in
            do {
                try await work.bringForward(app)
                guard !Task.isCancelled, let number else { return }
                note(.appIsFront(number, work.mark()))
            } catch {
                guard !Task.isCancelled else { return }
                reports.trouble(.app(error))
                if let number { note(.appFailed(number)) }
            }
        }
        opening = (number, task)
    }

    /// An app that is still on its way is not opened any more. The rest goes on without it.
    func stopOpening() {
        let number = opening?.number
        cancelOpening()
        if let number { follow(.appFailed(number)) }
    }

    private func cancelOpening() {
        opening?.task.cancel()
        opening = nil
    }

    // MARK: - Ending things

    /// Counts it, if it went out. Unless it was right, it is stopped, and nobody ever sees it.
    private func end(_ guess: RunningGuess<Work>?, _ outcome: GuessOutcome) {
        if let guess, guess.isUnsent, !outcome.isFailure {
            guess.reply.discard()
            return guess.task.cancel()
        }
        // A request that failed was not answered, so only what the API has counted is taken for spent.
        let request = guess?.reply.request
        let estimate = outcome.isFailure ? 0 : request.map(work.estimatedTokens) ?? 0
        let spent = guess?.reply.spent(estimatedInput: estimate) ?? .none
        reports.count { $0.adding(outcome, spent: spent) }
        guard outcome != .right else { return }
        guess?.reply.discard()
        guess?.task.cancel()
        if let request { work.takeBack(request) }
    }

    private func takeTries() -> [Try] {
        defer { tries = [] }
        return tries
    }

    private func judge(_ tries: [Try]) {
        for isLate in [false, true] {
            let outcomes = tries.filter { $0.isLate == isLate }.map(\.outcome)
            if !outcomes.isEmpty { reports.count { $0.judging(outcomes, onceReleased: isLate) } }
        }
    }

    private func forgetLook() {
        looking?.task.cancel()
        looking = nil
    }
}

extension HeadStartWork {
    /// Claude's answer is about this look, so from now on places and elements in it mean the ones of this look.
    func handingOver(_ look: Look) async throws -> Look {
        try Task.checkCancellation()
        await adopt(look)
        try Task.checkCancellation()
        return look
    }
}
