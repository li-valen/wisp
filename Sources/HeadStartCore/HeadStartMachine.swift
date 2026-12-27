/// Decides what may start before the user has finished talking. Plain logic: it is told what happened, and answers with what to
/// do. `HeadStart` carries that out.
///
/// The rules it keeps, whatever the order of events:
/// - Nothing is sent before the words have rested, and nothing at all when the hold was not a question.
/// - At most two early requests in one hold, never two at a time.
/// - A guess is only used if the final words are the same and the screen is too. Each one ends in exactly one outcome.
/// - The only thing done early is to bring forward one app that was clearly named.
public struct HeadStartMachine: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case pressed(HoldStart)
        /// The live transcript, all of it.
        case heard(String)
        /// It is `wakesAt`.
        case woke(ScreenMark)
        case looked(Int, ScreenMark), lookFailed(Int)
        case appIsFront(ScreenMark), appFailed
        case guessFailed(Int)
        case released(ScreenMark)
        /// Another app's shortcut, a quick tap, a stop, or no words.
        case dropped
    }

    public enum Effect: Equatable, Sendable {
        case openConnection, warmVoice
        case look(Int, isFirst: Bool)
        case bringForward(AppName)
        case guess(Int, words: String, look: Int)
        /// The guess is over. Unless it was right, take it back unseen.
        case settle(Int, GuessOutcome)
    }

    /// What to answer the question with, by number.
    public enum Decision: Equatable, Sendable {
        case early(guess: Int)
        case fresh(look: Int)
    }

    typealias Result = (machine: HeadStartMachine, effects: [Effect])
    private typealias Step = (hold: Hold?, effects: [Effect])

    public let settings: HeadStartSettings
    private let hold: Hold?
    /// Of looks and guesses. A number is never used again, so news of an earlier hold cannot be taken for this one's.
    private let lastNumber: Int

    public init(settings: HeadStartSettings) {
        self.init(settings: settings, hold: nil, lastNumber: 0)
    }

    private init(settings: HeadStartSettings, hold: Hold?, lastNumber: Int) {
        self.settings = settings
        self.hold = hold
        self.lastNumber = lastNumber
    }

    public var isHolding: Bool { hold != nil }
    public var isReleased: Bool { hold?.release != nil }

    public func handling(_ event: Event, at now: Moment) -> (machine: HeadStartMachine, effects: [Effect]) {
        guard case .pressed(let start) = event else {
            return hold.map { after(step(event, $0, at: now)) } ?? (self, [])
        }
        let leftover = hold.map(dropping) ?? []
        let new = Hold(start, at: now, language: settings.language)
        guard settings.isOn else { return after((new, leftover)) }
        let (looking, look) = looking(new, mark: start.mark)
        return after((looking, leftover + [.openConnection, .warmVoice] + look))
    }

    /// Ends the hold. `final` is what the user said in the end. Nil if there is no hold, as after `.dropped`, or if it was not
    /// released.
    public func deciding(_ final: String, at now: Moment) -> (machine: HeadStartMachine, decision: Decision?, effects: [Effect]) {
        guard let hold, let release = hold.release, let look = hold.look else { return (self, nil, []) }
        let over = after((nil, [])).machine
        guard let guess = hold.guess else { return (over, .fresh(look: look.number), []) }
        let outcome = outcome(of: guess, release: release, final: SpokenWords(final, language: settings.language))
        let decision = outcome == .right ? Decision.early(guess: guess.number) : .fresh(look: look.number)
        return (over, decision, [.settle(guess.number, outcome)])
    }

    /// Switches it on or off. A guess that is under way is taken back, and the hold goes on without it.
    public func switched(on isOn: Bool) -> (machine: HeadStartMachine, effects: [Effect]) {
        var next = hold
        next?.guess = nil
        next?.hasGuessFailed = true
        next?.opening = .over
        let settings = HeadStartSettings(isOn: isOn, language: settings.language)
        return (HeadStartMachine(settings: settings, hold: next, lastNumber: lastNumber), hold.map(dropping) ?? [])
    }

    /// When to send `.woke`, or nil if only news can change anything.
    public func wakesAt(after now: Moment) -> Moment? {
        guard settings.isOn, let hold, hold.release == nil else { return nil }
        let guess = hold.wantsGuess ? [hold.changedAt + HeadStartSettings.lookAhead, hold.guessIsDue] : []
        let doubt = hold.guess?.strayedAt.map { $0 + HeadStartSettings.doubt }
        return (guess + [hold.openingIsDue, doubt].compactMap { $0 }).filter { $0 > now }.min()
    }

    // MARK: - Steps

    private func after(_ step: Step) -> Result {
        let used = step.effects.map { effect in
            switch effect {
            case let .look(number, _), let .guess(number, _, _): return number
            default: return 0
            }
        }
        let last = max(lastNumber, used.max() ?? 0)
        return (HeadStartMachine(settings: settings, hold: step.hold, lastNumber: last), step.effects)
    }

    private func step(_ event: Event, _ hold: Hold, at now: Moment) -> Step {
        switch event {
        case .pressed: return (hold, [])
        case .dropped: return (nil, dropping(hold))
        case .released(let mark): return releasing(hold, mark: mark, at: now)
        case .heard(let text):
            guard hold.release == nil else { return (hold, []) }
            return (hold.hearing(text, words: SpokenWords(text, language: settings.language), at: now), [])
        case .woke(let mark): return waking(hold, mark: mark, at: now)
        case let .looked(number, mark):
            return guessing(noting(.ready(since: now), of: number, in: hold), mark: mark, at: now, mayLook: false)
        case .lookFailed(let number): return (noting(.failed, of: number, in: hold), [])
        case .appIsFront(let mark): return appOver(hold, mark: mark, at: now)
        case .appFailed: return appOver(hold, mark: nil, at: now)
        case .guessFailed(let number): return failing(number, in: hold)
        }
    }

    private func dropping(_ hold: Hold) -> [Effect] {
        hold.guess.map { [.settle($0.number, .abandoned)] } ?? []
    }

    private func waking(_ hold: Hold, mark: ScreenMark, at now: Moment) -> Step {
        guard settings.isOn, hold.release == nil else { return (hold, []) }
        var (next, effects) = (hold, [Effect]())
        if let guess = hold.guess, let strayedAt = guess.strayedAt, now >= strayedAt + HeadStartSettings.doubt {
            next.guess = nil
            effects = [.settle(guess.number, .wordsChanged)]
        }
        // An app that is not running is started once the keys are up: some look at Option while they start.
        if let due = next.openingIsDue, now >= due, let app = next.named?.app, app.isRunning {
            next.opening = .underWay
            return (next, effects + [.bringForward(app)])
        }
        let step = guessing(next, mark: mark, at: now, mayLook: true)
        return (step.hold, effects + step.effects)
    }

    /// Sends the words as they are if they have rested and there is a picture that fits. If not, gets that picture.
    private func guessing(_ hold: Hold, mark: ScreenMark, at now: Moment, mayLook: Bool) -> Step {
        guard settings.isOn, hold.wantsGuess, now >= hold.changedAt + HeadStartSettings.lookAhead else { return (hold, []) }
        guard hold.isLookFresh(for: mark, at: max(now, hold.guessIsDue)), let look = hold.look else {
            return mayLook ? looking(hold, mark: mark) : (hold, [])
        }
        guard case .ready = look.state, now >= hold.guessIsDue else { return (hold, []) }
        var next = hold
        let number = lastNumber + 1
        next.guess = Hold.Guess(number: number, words: hold.words, mark: look.mark, sentAt: now)
        next.guessesSent += 1
        let old = hold.guess.map { [Effect.settle($0.number, .wordsChanged)] } ?? []
        return (next, old + [.guess(number, words: hold.text, look: look.number)])
    }

    private func looking(_ hold: Hold, mark: ScreenMark) -> (Hold?, [Effect]) {
        var next = hold
        let number = lastNumber + 1
        next.look = Hold.Look(number: number, mark: mark)
        return (next, [.look(number, isFirst: hold.look == nil)])
    }

    private func noting(_ state: Hold.Look.State, of number: Int, in hold: Hold) -> Hold {
        guard hold.look?.number == number else { return hold }
        var next = hold
        next.look?.state = state
        return next
    }

    /// The connection is opened again, because the question will need it in a moment.
    private func failing(_ number: Int, in hold: Hold) -> Step {
        guard hold.guess?.number == number else { return (hold, []) }
        var next = hold
        next.guess = nil
        next.hasGuessFailed = true
        return (next, [.settle(number, .failed), .openConnection])
    }

    /// The screen as it is now is what the question is about, so everything that is out of date is renewed.
    private func releasing(_ hold: Hold, mark: ScreenMark, at now: Moment) -> Step {
        guard hold.release == nil else { return (hold, []) }
        var next = hold
        var effects: [Effect] = []
        if settings.isOn, let due = hold.openingIsDue, now >= due, let app = hold.named?.app {
            next.opening = .underWay
            effects += [.bringForward(app)]
        }
        if settings.isOn, now - hold.startedAt > HeadStartSettings.connectionLife { effects += [.openConnection] }
        next.release = Hold.Release(at: now, mark: mark)
        guard !hold.isLookFresh(for: mark, at: now) else { return (next, effects) }
        let step = looking(next, mark: mark)
        return (step.0, effects + step.1)
    }

    /// The screen shows another app now, unless `mark` is nil because it did not open. A guess and a question both need that one.
    private func appOver(_ hold: Hold, mark: ScreenMark?, at now: Moment) -> Step {
        guard hold.opening == .underWay else { return (hold, []) }
        var next = hold
        next.opening = .over
        let mark = mark ?? hold.release?.mark ?? hold.look?.mark ?? hold.start.mark
        guard hold.release != nil else { return guessing(next, mark: mark, at: now, mayLook: true) }
        return hold.isLookFresh(for: mark, at: now) ? (next, []) : looking(next, mark: mark)
    }

    private func outcome(of guess: Hold.Guess, release: Hold.Release, final: SpokenWords) -> GuessOutcome {
        guard guess.words == final else { return .wordsChanged }
        let isSameScreen = guess.mark.isSame(as: release.mark, pointerMatters: final.mayMeanPointer)
        return isSameScreen && release.at - guess.sentAt <= HeadStartSettings.guessLife ? .right : .screenChanged
    }
}
