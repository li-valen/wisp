/// Lets Wisp start before the user has finished talking: gets everything ready while the keys are down, and asks Claude early
/// once the words have rested. `HeadStartMachine` decides, this carries it out.
///
/// Call `pressed()`, `heard(_:)` with every live transcript, `voice(isTalking:)`, `released()`, and then `answer(to:)` with
/// the final one. Call `drop()` whenever the hold ends in another way. Switched off, it does nothing until the release, and
/// then only looks.
@MainActor
public final class HeadStart<Work: HeadStartWork> {
    public typealias Look = Work.Look

    /// The counters. Save them whenever `onRecord` is called.
    public private(set) var record: GuessRecord
    public var onRecord: ((GuessRecord) -> Void)?
    public var onTrouble: ((HeadStartTrouble) -> Void)?

    private let work: Work
    private let clock: any HeadStartClock
    private var machine: HeadStartMachine
    private var looking: [Int: Task<Look, Error>] = [:]
    /// The looks that are there.
    private var looks: [Int: Look] = [:]
    private var guesses: [Int: RunningGuess<Look>] = [:]
    private var waking: Task<Void, Never>?
    /// Whether this hold goes without a guess because too many were wrong.
    private var isResting = false

    /// The latest news about the voice in this hold.
    private var isTalking: Bool?

    var looksInMemory: Int { looks.count }

    public init(
        work: Work, clock: any HeadStartClock = SystemClock(), settings: HeadStartSettings = .standard,
        record: GuessRecord = GuessRecord()
    ) {
        self.work = work
        self.clock = clock
        self.record = record
        machine = HeadStartMachine(settings: settings)
    }

    /// The setting. Switching it off takes back a guess that is under way.
    public var isOn: Bool {
        get { machine.settings.isOn }
        set {
            guard newValue != isOn else { return }
            let next = machine.switched(on: newValue)
            follow(next.machine, next.effects)
        }
    }

    // MARK: - The hold

    /// The keys went down.
    public func pressed() {
        drop()
        isTalking = nil
        isResting = isOn && work.canGuess && !record.mayGuess
        let mayGuess = work.canGuess && record.mayGuess
        apply(.pressed(HoldStart(mark: work.mark(), mayGuess: mayGuess, apps: isOn ? work.apps : [])))
    }

    /// The live transcript changed. Hand in all of it, not only what is new.
    public func heard(_ transcript: String) { apply(.heard(transcript)) }

    /// Whether the user can be heard talking right now. Call it whenever that may have changed, as often as you like. It keeps
    /// guesses from going out between two words.
    public func voice(isTalking: Bool) {
        guard isTalking != self.isTalking else { return }
        self.isTalking = isTalking
        apply(.voice(isTalking: isTalking))
    }

    /// The keys are up. Call it at once, and not when the final transcript is there: what is on the screen now is what the
    /// question is about.
    public func released() { apply(.released(work.mark())) }

    /// The hold was no question, or everything has to stop. Takes back whatever is under way and forgets it.
    public func drop() {
        apply(.dropped)
        forgetLooks()
    }

    /// Ends the hold with the final transcript. Call `drop()` instead if it has no words. Throws `CancellationError` if the hold
    /// was dropped, or whatever kept Wisp from looking at the screen.
    public func answer(to words: String) async throws -> HeadStartAnswer<Look> {
        switch try await settle(on: words) {
        case .early(let guess): return .early(EarlyAnswer(words: guess.words, look: guess.look, pieces: guess.pieces()))
        case .fresh(let look): return .fresh(look)
        }
    }

    package func settle(on words: String) async throws -> Settled<Look> {
        if machine.isHolding, !machine.isReleased { released() }
        let (next, decision, effects) = machine.deciding(words, at: clock.now)
        guard let decision else { throw CancellationError() }
        follow(next, effects)
        if isResting { note(record.afterQuestionWithoutGuess()) }
        switch decision {
        case .early(let number):
            guard let guess = guesses.removeValue(forKey: number) else { throw CancellationError() }
            forgetLooks()
            return .early(guess)
        case .fresh(let number):
            guard let look = looking[number] else { throw CancellationError() }
            forgetLooks(except: number)
            // By then another hold may have looks of its own.
            defer { (looking[number], looks[number]) = (nil, nil) }
            let value = try await look.value
            try Task.checkCancellation()
            return .fresh(value)
        }
    }

    // MARK: - Following the machine

    private func apply(_ event: HeadStartMachine.Event) {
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
                self.apply(.woke(self.work.mark()))
            }
        }
    }

    private func carryOut(_ effect: HeadStartMachine.Effect) {
        switch effect {
        case .openConnection: work.openConnection()
        case .warmVoice: work.warmVoice()
        case let .look(number, isFirst): look(number, isFirst: isFirst)
        case .bringForward(let app): bringForward(app)
        case let .guess(number, words, look): guess(number, words: words, look: look)
        case let .settle(number, outcome): settle(number, outcome)
        }
    }

    private func look(_ number: Int, isFirst: Bool) {
        looking[number] = Task { [work] in
            do {
                let look = try await work.look(isFirst: isFirst)
                try Task.checkCancellation()
                looks[number] = look
                apply(.looked(number, work.mark()))
                return look
            } catch {
                // From the release on, `answer(to:)` throws it.
                if !Task.isCancelled, machine.isHolding, !machine.isReleased { onTrouble?(.look(error)) }
                apply(.lookFailed(number))
                throw error
            }
        }
    }

    private func bringForward(_ app: AppName) {
        Task { [work] in
            do {
                try await work.bringForward(app)
                apply(.appIsFront(work.mark()))
            } catch {
                onTrouble?(.app(error))
                apply(.appFailed)
            }
        }
    }

    private func guess(_ number: Int, words: String, look: Int) {
        guard let look = looks[look] else { return apply(.guessFailed(number)) }
        let reply = HeldReply()
        let task = Task { [work] in
            do {
                try await work.ask(words, with: look) { reply.hear($0) }
                reply.end(nil)
            } catch {
                reply.end(error)
                // Not in the list: it was taken back, or handed over and its reader gets the error.
                guard guesses[number] != nil else { return }
                onTrouble?(.guess(error))
                apply(.guessFailed(number))
            }
        }
        guesses[number] = RunningGuess(words: words, look: look, reply: reply, task: task)
    }

    /// A right guess stays in the list until it is handed over. Any other is stopped, and nobody ever sees it.
    private func settle(_ number: Int, _ outcome: GuessOutcome) {
        let guess = guesses[number]
        // A request that failed was not answered, so only what the API has counted is taken for spent.
        let estimate = outcome == .failed ? 0 : guess.map { work.estimatedTokens(for: $0.words, with: $0.look) } ?? 0
        note(record.adding(outcome, spent: guess?.reply.spent(estimatedInput: estimate) ?? .none))
        guard outcome != .right else { return }
        guess?.reply.discard()
        guess?.task.cancel()
        guesses[number] = nil
    }

    private func note(_ next: GuessRecord) {
        record = next
        onRecord?(next)
    }

    private func forgetLooks(except kept: Int? = nil) {
        looking.filter { $0.key != kept }.values.forEach { $0.cancel() }
        looking = looking.filter { $0.key == kept }
        looks = looks.filter { $0.key == kept }
    }
}
