/// What is known when the keys go down.
public struct HoldStart: Equatable, Sendable {
    public let mark: ScreenMark
    /// False when the connection is not made for early requests, or while they rest.
    public let mayGuess: Bool
    /// The same once the keys are up, when the words are mostly complete.
    public let mayGuessOnceReleased: Bool
    /// Whether somebody says when the words have settled. Then no time of our own tells whether the last one is there.
    public let tellsSettled: Bool
    /// The apps that may be opened early, if they are known already.
    public let apps: [AppName]

    public init(mark: ScreenMark, mayGuess: Bool, mayGuessOnceReleased: Bool? = nil, tellsSettled: Bool = false, apps: [AppName] = []) {
        self.mark = mark
        self.mayGuess = mayGuess
        self.mayGuessOnceReleased = mayGuessOnceReleased ?? mayGuess
        self.tellsSettled = tellsSettled
        self.apps = apps
    }
}

/// One press of the keys, from going down to the decision. A value: every change makes a new one.
struct Hold: Equatable, Sendable {
    /// The latest picture and element list, of which this only knows the number.
    struct Look: Equatable, Sendable {
        enum State: Equatable, Sendable { case taking, ready(since: Moment), failed }

        let number: Int
        let mark: ScreenMark
        var state: State = .taking
    }

    struct Guess: Equatable, Sendable {
        let number: Int
        let words: SpokenWords
        /// Of the screen it is about.
        let mark: ScreenMark
        let sentAt: Moment
        /// Since when the live words have been different.
        var strayedAt: Moment?
    }

    struct Check: Equatable, Sendable {
        let mark: ScreenMark
        let at: Moment
    }

    struct NamedApp: Equatable, Sendable {
        let app: AppName
        let since: Moment
        /// Whether the request goes on after the name, so that the name cannot get longer.
        let isFollowed: Bool
    }

    /// Unknown until somebody says so. Then only the transcript counts.
    enum Voice: Equatable, Sendable { case unknown, talking, quiet(since: Moment) }
    enum Opening: Equatable, Sendable { case notYet, underWay(Int), over }

    let start: HoldStart
    /// The apps that may be opened early. None as long as nobody asked for one, or if Wisp may not do things.
    var apps: [AppName]
    let startedAt: Moment
    let language: String
    var text = ""
    var words: SpokenWords
    var changedAt: Moment
    /// Since when these words are known to have settled.
    var settledAt: Moment?
    /// What the words so far allow.
    var leave = EarlyLeave.all
    var voice = Voice.unknown
    var look: Look?
    /// The screen when it was last checked, to tell whether it has come to rest.
    var lastCheck: Check?
    var guess: Guess?
    var guessesSent = 0
    var looksTaken = 0
    /// Whether this hold is done with guessing, because one failed or it was switched off.
    var isDoneGuessing = false
    var named: NamedApp?
    var opening = Opening.notYet
    var isReleased = false

    init(_ start: HoldStart, at now: Moment, language: String) {
        self.start = start
        apps = start.apps
        self.language = language
        startedAt = now
        words = SpokenWords("", language: language)
        changedAt = now
    }

    /// Whether the words as they are now are worth an early request.
    var wantsGuess: Bool {
        if case .underWay = opening { return false }
        if start.tellsSettled, settledAt == nil { return false }
        return (isReleased ? start.mayGuessOnceReleased : start.mayGuess) && leave.mayAsk && !isDoneGuessing && guessesSent < HeadStartSettings.guessesPerHold
            && words.count >= HeadStartSettings.leastWords && guess?.words != words
    }

    /// When the words will have rested.
    var guessIsDue: Moment {
        let begin = startedAt + HeadStartSettings.shortestHold, asEver = sooner(complete(max(changedAt + HeadStartSettings.steady, begin)))
        // With the plan a second one needs a new process, while the one for the question itself stands ready.
        guard isReleased, guessesSent == 0, case let .quiet(since) = voice else { return asEver }
        let heardAll = changedAt >= since ? begin : since + HeadStartSettings.lagOnceReleased
        return min(asEver, max(changedAt + HeadStartSettings.steadyOnceReleased, heardAll))
    }

    /// When to look for that guess, so that the picture is there when it goes out. A quick tap or another app's shortcut never takes one.
    var lookIsDue: Moment { max(guessIsDue - HeadStartSettings.lookAhead, startedAt + HeadStartSettings.shortestHold) }

    /// When the app that was named may be opened, or nil if there is none left to open. A name at the end can still get
    /// longer, as in "open mail from Anna", so it has to wait like a guess.
    var openingIsDue: Moment? {
        guard opening == .notYet, leave.mayOpen, let named else { return nil }
        let rested = max(named.since + HeadStartSettings.steady, startedAt + HeadStartSettings.shortestHold)
        return named.isFollowed ? rested : sooner(complete(rested))
    }

    /// Words that have settled go out at once, which is with the next look at the screen.
    private func sooner(_ rested: Moment) -> Moment {
        guard let settledAt else { return rested }
        return min(rested, max(settledAt + .milliseconds(1), startedAt + HeadStartSettings.shortestHold))
    }

    /// When nothing more is on its way, for a text that has rested by then. A transcript also rests between two words, and it
    /// lags behind the voice.
    private func complete(_ rested: Moment) -> Moment {
        let atTheLatest = changedAt + HeadStartSettings.restWhileHeard
        switch voice {
        case .unknown: return rested
        case .talking: return max(rested, atTheLatest)
        // Text that came after the last sound is most likely the end of it.
        case .quiet(let since):
            return changedAt >= since ? rested : max(rested, min(since + HeadStartSettings.recognizerLag, atTheLatest))
        }
    }

    /// Whether the latest look shows what the question is about, and will at `moment`.
    func isLookFresh(for mark: ScreenMark, at moment: Moment) -> Bool {
        guard let look, look.state != .failed else { return false }
        // From the release on, that is the screen as it was then, however old the look gets.
        if isReleased { return true }
        guard look.mark.isSame(as: mark) else { return false }
        guard case .ready(let since) = look.state else { return true }
        return moment - since <= HeadStartSettings.lookLife
    }

    /// Whether the pointer or the screen is on the move. A picture would be out of date at once.
    func isMoving(_ mark: ScreenMark, at now: Moment) -> Bool {
        guard let lastCheck, now - lastCheck.at <= HeadStartSettings.check * 2 else { return false }
        return !lastCheck.mark.isSame(as: mark)
    }

    func hearing(_ text: String, _ leave: EarlyLeave = .all, at now: Moment) -> Hold {
        let words = SpokenWords(text, language: language)
        var next = self
        (next.text, next.leave) = (text, leave)
        if words != self.words { (next.words, next.changedAt, next.settledAt) = (words, now, nil) }
        next.named = ClearlyNamedApp.find(in: words, among: apps).map { match in
            let since = named?.app == match.app ? named?.since : nil
            return NamedApp(app: match.app, since: since ?? now, isFollowed: match.isFollowed)
        }
        next.guess?.strayedAt = guess?.words == words ? nil : guess?.strayedAt ?? now
        return next
    }
}
