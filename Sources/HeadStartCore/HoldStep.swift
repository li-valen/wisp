/// A hold in the middle of one event: what has become of it so far, and what is to be done. Every rule makes a new one.
struct HoldStep {
    typealias Effect = HeadStartMachine.Effect

    private(set) var hold: Hold
    private(set) var effects: [Effect]
    /// Of looks, guesses and openings.
    private(set) var lastNumber: Int
    let now: Moment

    init(_ hold: Hold, effects: [Effect] = [], lastNumber: Int, now: Moment) {
        self.hold = hold
        self.effects = effects
        self.lastNumber = lastNumber
        self.now = now
    }

    func handling(_ event: HeadStartMachine.Event) -> HoldStep {
        switch event {
        case .pressed, .dropped: return self  // these begin and end a hold, which is up to the machine
        case .found(let apps): return changing { $0.apps = apps }
        case let .heard(text, leave): return changing { $0 = $0.hearing(text, leave, at: now) }.opening()
        case .settled: return changing { $0.settledAt = now }.opening()
        case .voice(let quietSince):
            return changing { $0.voice = quietSince.map { .quiet(since: $0) } ?? .talking }.opening()
        case .woke(let mark): return waking(mark)
        case let .looked(number, mark): return noting(.ready(since: now), of: number).guessing(mark, mayLook: false)
        case .lookFailed(let number): return noting(.failed, of: number)
        case let .appIsFront(number, mark): return appOver(number, mark)
        case .appFailed(let number): return appOver(number, nil)
        case let .guessFailed(number, isTurnedAway): return guessFailed(number, isTurnedAway ? .turnedAway : .failed)
        case .released(let mark): return releasing(mark)
        }
    }

    /// The hold is no question after all, or goes on without early work.
    var abandoned: [Effect] { hold.guess.map { [.settle($0.number, .abandoned)] } ?? [] }

    // MARK: - Pieces

    private func changing(_ change: (inout Hold) -> Void) -> HoldStep {
        var next = self
        change(&next.hold)
        return next
    }

    private func doing(_ effect: Effect) -> HoldStep {
        var next = self
        next.effects += [effect]
        return next
    }

    /// Takes the next number, so that news of an earlier look, guess or opening can never be taken for this one's.
    private func numbered(_ effect: (Int) -> Effect, _ change: (inout Hold, Int) -> Void) -> HoldStep {
        var next = doing(effect(lastNumber + 1))
        next.lastNumber += 1
        change(&next.hold, next.lastNumber)
        return next
    }

    private func settling(_ outcome: GuessOutcome) -> HoldStep {
        guard let guess = hold.guess else { return self }
        return doing(.settle(guess.number, outcome)).changing { $0.guess = nil }
    }

    private func looking(_ mark: ScreenMark) -> HoldStep {
        numbered { .look($0) } _: { hold, number in
            hold.look = Hold.Look(number: number, mark: mark)
            hold.looksTaken += 1
        }
    }

    private func noting(_ state: Hold.Look.State, of number: Int) -> HoldStep {
        hold.look?.number == number ? changing { $0.look?.state = state } : self
    }

    // MARK: - Rules

    /// Only the clock says that the pointer has come to rest or that the screen has moved on, so it is looked up now and then.
    private func waking(_ mark: ScreenMark) -> HoldStep {
        let isAhead = now < hold.guessIsDue
        // One that failed would only fail again. The release has its own.
        let mayLook = !hold.isReleased && hold.look?.state != .failed && (isAhead || !hold.isMoving(mark, at: now))
        return givingUp(mark).changing { $0.lastCheck = Hold.Check(mark: mark, at: now) }.opening().guessing(mark, mayLook: mayLook)
    }

    /// Takes back a guess that cannot be right any more: the words have been different for a while, or the screen is.
    private func givingUp(_ mark: ScreenMark) -> HoldStep {
        guard let guess = hold.guess else { return self }
        if let strayedAt = guess.strayedAt, now >= strayedAt + HeadStartSettings.doubt { return settling(.wordsChanged) }
        return hold.isReleased || guess.mark.isSame(as: mark) ? self : settling(.screenChanged)
    }

    /// Brings an app forward that was clearly named. One that is not running is started once the keys are up, because some apps
    /// start in another way while Option is down.
    private func opening() -> HoldStep {
        guard let due = hold.openingIsDue, now >= due, let app = hold.named?.app, app.isRunning || hold.isReleased else {
            return self
        }
        return numbered { .bringForward($0, app) } _: { $0.opening = .underWay($1) }
    }

    /// Sends the words as they are if they have rested and there is a picture that fits. If not, gets that picture.
    private func guessing(_ mark: ScreenMark, mayLook: Bool) -> HoldStep {
        let due = hold.guessIsDue
        // Nothing that is sent early says what was circled.
        guard hold.wantsGuess, !mark.isCircled, now >= hold.lookIsDue else { return self }
        guard hold.isLookFresh(for: mark, at: max(now, due)), let look = hold.look else {
            return mayLook && hold.looksTaken < HeadStartSettings.looksPerHold ? looking(mark) : self
        }
        guard case .ready = look.state, now >= due else { return self }
        return settling(.wordsChanged).numbered { .guess($0, words: hold.text, look: look.number) } _: { hold, number in
            hold.guess = Hold.Guess(number: number, words: hold.words, mark: look.mark, sentAt: now)
            hold.guessesSent += 1
        }
    }

    /// The connection is opened again, because the question will need it in a moment.
    private func guessFailed(_ number: Int, _ outcome: GuessOutcome) -> HoldStep {
        guard hold.guess?.number == number else { return self }
        return settling(outcome).changing { $0.isDoneGuessing = true }.doing(.openConnection)
    }

    /// The screen as it is now is what the question is about, so there is always a look now, and an earlier guess is held against it. The
    /// words may still be on their way, so the question can also be guessed after this.
    private func releasing(_ mark: ScreenMark) -> HoldStep {
        guard !hold.isReleased else { return self }
        let isOld = hold.guess.map { now - $0.sentAt > HeadStartSettings.guessLife } ?? false
        let released = (isOld ? settling(.screenChanged) : givingUp(mark)).changing { hold in
            hold.isReleased = true
            // Nobody talks to Wisp any more. The last word may still be on its way.
            if hold.voice == .talking { hold.voice = .quiet(since: now) }
        }
        let isConnectionOld = now - hold.startedAt > HeadStartSettings.connectionLife
        let ready = (isConnectionOld ? released.doing(.openConnection) : released).opening()
        return ready.looking(mark)
    }

    /// The screen shows another app now, unless `mark` is nil because it did not come. A guess and a question both need that one.
    private func appOver(_ number: Int, _ mark: ScreenMark?) -> HoldStep {
        guard hold.opening == .underWay(number) else { return self }
        let over = changing { $0.opening = .over }
        guard hold.isReleased else {
            return over.guessing(mark ?? hold.look?.mark ?? hold.start.mark, mayLook: true)
        }
        // A guess from before this opens the app itself, so it goes on with the look it has.
        guard let mark, hold.guess == nil else { return over.guessing(hold.start.mark, mayLook: false) }
        return over.looking(mark)
    }
}
