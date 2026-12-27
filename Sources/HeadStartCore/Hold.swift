/// What is known when the keys go down.
public struct HoldStart: Equatable, Sendable {
    public let mark: ScreenMark
    /// False when the connection is not made for early requests, or while they rest.
    public let mayGuess: Bool
    /// The apps that may be opened early. None if Wisp may not do things.
    public let apps: [AppName]

    public init(mark: ScreenMark, mayGuess: Bool, apps: [AppName] = []) {
        self.mark = mark
        self.mayGuess = mayGuess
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
        let mark: ScreenMark
        let sentAt: Moment
        /// Since when the live words have been different.
        var strayedAt: Moment?
    }

    struct NamedApp: Equatable, Sendable {
        let app: AppName
        let since: Moment
        /// Whether the request goes on after the name, so that the name cannot get longer.
        let isFollowed: Bool
    }

    struct Release: Equatable, Sendable {
        let at: Moment
        let mark: ScreenMark
    }

    /// Unknown until somebody says so. Then only the transcript counts.
    enum Voice: Equatable, Sendable { case unknown, talking, quiet(since: Moment) }
    enum Opening: Equatable, Sendable { case notYet, underWay, over }

    let start: HoldStart
    let startedAt: Moment
    var text = ""
    var words: SpokenWords
    var changedAt: Moment
    var voice = Voice.unknown
    var look: Look?
    var guess: Guess?
    var guessesSent = 0
    var hasGuessFailed = false
    var named: NamedApp?
    var opening = Opening.notYet
    var release: Release?

    init(_ start: HoldStart, at now: Moment, language: String) {
        self.start = start
        startedAt = now
        words = SpokenWords("", language: language)
        changedAt = now
    }

    /// Whether the words as they are now are worth an early request.
    var wantsGuess: Bool {
        start.mayGuess && release == nil && !hasGuessFailed && opening != .underWay
            && guessesSent < HeadStartSettings.guessesPerHold && words.count >= HeadStartSettings.leastWords
            && guess?.words != words
    }

    /// When the words will have rested, or nil while the user can be heard talking. A transcript also rests between two words.
    var guessIsDue: Moment? {
        let rested = max(changedAt + HeadStartSettings.steady, startedAt + HeadStartSettings.shortestHold)
        switch voice {
        case .unknown: return rested
        case .talking: return nil
        // Text that came after the last sound is most likely the end of it.
        case .quiet(let since): return changedAt >= since ? rested : max(rested, since + HeadStartSettings.recognizerLag)
        }
    }

    /// When the app that was named may be opened, or nil if there is none left to open.
    var openingIsDue: Moment? {
        guard opening == .notYet, let named, named.isFollowed || voice != .talking else { return nil }
        return max(named.since + HeadStartSettings.steady, startedAt + HeadStartSettings.shortestHold)
    }

    /// Whether the latest look still shows the screen as it is, and will at `moment`.
    func isLookFresh(for mark: ScreenMark, at moment: Moment) -> Bool {
        guard let look, look.mark.isSame(as: mark, pointerMatters: words.mayMeanPointer) else { return false }
        switch look.state {
        case .taking: return true
        case .ready(let since): return moment - since <= HeadStartSettings.lookLife
        case .failed: return false
        }
    }

    func hearing(_ text: String, words: SpokenWords, at now: Moment) -> Hold {
        var next = self
        next.text = text
        if words != self.words { (next.words, next.changedAt) = (words, now) }
        next.named = ClearlyNamedApp.find(in: words, among: start.apps).map { match in
            let since = named?.app == match.app ? named?.since : nil
            return NamedApp(app: match.app, since: since ?? now, isFollowed: match.isFollowed)
        }
        next.guess?.strayedAt = guess?.words == words ? nil : guess?.strayedAt ?? now
        return next
    }
}
