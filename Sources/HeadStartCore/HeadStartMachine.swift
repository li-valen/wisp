/// Decides what may start before the user has finished talking. Plain logic: it is told what happened, and answers with what to
/// do. `HoldRun` carries that out, and `HoldStep` holds the rules for each event.
///
/// What it keeps to, whatever the order of events:
/// - Nothing at all happens before the keys have been down for long enough to be a question: no picture, no request, no app.
/// - Nothing is sent before the words have rested, and nothing at all when the hold was not a question.
/// - Nothing is sent or opened for words that are, or can still become, something the app answers by itself.
/// - At most two early requests in one hold, never two at a time.
/// - A guess is only used if the final words are the same and the screen is too. Each one ends in exactly one outcome.
/// - The only thing done early is to bring forward one app or page that was clearly named.
public struct HeadStartMachine: Equatable, Sendable {
    public enum Event: Equatable, Sendable {
        case pressed(HoldStart)
        /// The apps that may be opened, once it is known that they are needed.
        case found([AppName])
        /// The live transcript, all of it. It may go on after the release, until the final one is there.
        case heard(String, EarlyLeave = .all)
        /// What was heard last has not changed for a while, by a recognizer that knows how much of the sound it has read. Then nobody has to wait for
        /// the words to rest, or to work out where the voice ends.
        case settled
        /// Since when the user cannot be heard any more, or nil while they can. Optional: without it only the transcript counts.
        case voice(quietSince: Moment?)
        /// It is `wakesAt`.
        case woke(ScreenMark)
        case looked(Int, ScreenMark), lookFailed(Int)
        case appIsFront(Int, ScreenMark), appFailed(Int)
        /// `isTurnedAway`: the API takes nothing more for now.
        case guessFailed(Int, isTurnedAway: Bool)
        case released(ScreenMark)
        /// Another app's shortcut, a quick tap, a stop, or no words.
        case dropped
    }

    public enum Effect: Equatable, Sendable {
        case openConnection
        case look(Int)
        case bringForward(Int, AppName)
        case guess(Int, words: String, look: Int)
        /// The guess is over. Take it back unseen.
        case settle(Int, GuessOutcome)
    }

    /// What to answer the question with.
    public struct Decision: Equatable, Sendable {
        /// The guess with the right words, if there is one. It still has to be about the right screen: if it was asked with
        /// another look than `look`, both have to show the same.
        public let guess: Int?
        /// What to ask with otherwise.
        public let look: Int
        /// An app that was clearly named and is not on its way yet. Open it once the look is there.
        public let app: AppName?
    }

    public let settings: HeadStartSettings
    private let hold: Hold?
    /// Of looks, guesses and openings, also of earlier holds.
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
    public var isReleased: Bool { hold?.isReleased ?? false }
    /// Whether a guess with the words as they are now is under way.
    public var isAsked: Bool { hold.map { hold in hold.guess?.words == hold.words } ?? false }

    public func handling(_ event: Event, at now: Moment) -> (machine: HeadStartMachine, effects: [Effect]) {
        if case .pressed(let start) = event { return pressing(start, at: now) }
        guard let step = step(at: now) else { return (self, []) }
        if case .dropped = event { return (over, step.abandoned) }
        return after(step.handling(event))
    }

    /// Ends the hold. `final` is what the user said in the end. Nil if there is no hold, as after `.dropped`, or if it was not
    /// released.
    public func deciding(_ final: String, _ leave: EarlyLeave = .all) -> (machine: HeadStartMachine, decision: Decision?, effects: [Effect]) {
        guard let hold, hold.isReleased, let look = hold.look else { return (self, nil, []) }
        let words = SpokenWords(final, language: settings.language)
        let right = hold.guess.flatMap { $0.words == words ? $0.number : nil }
        let wrong = right == nil ? hold.guess.map { [Effect.settle($0.number, .wordsChanged)] } ?? [] : []
        // Only the final words tell whether a name at the end was all of it.
        // A page comes too late then: Claude is asked about the screen without it, and opens it by itself.
        let app = hold.opening == .notYet && leave.mayOpen ? ClearlyNamedApp.find(in: words, among: hold.apps.filter { $0.address == nil })?.app : nil
        return (over, Decision(guess: right, look: look.number, app: app), wrong)
    }

    /// When to send `.woke`, or nil if only news can change anything.
    public func wakesAt(after now: Moment) -> Moment? {
        guard let hold else { return nil }
        let due = hold.wantsGuess ? hold.guessIsDue : nil
        let doubt = hold.guess?.strayedAt.map { $0 + HeadStartSettings.doubt }
        let times = [due == nil ? nil : hold.lookIsDue, due, hold.openingIsDue, doubt]
            .compactMap { $0 }.filter { $0 > now }
        // The pointer and the screen can move without any news, until the release settles what the question is about.
        let isWatching = !hold.isReleased && (hold.guess != nil || due.map { $0 <= now } ?? false)
        guard isWatching else { return times.min() }
        let check = max(hold.lastCheck.map { $0.at + HeadStartSettings.check } ?? now, now + .milliseconds(1))
        return (times + [check]).min()
    }

    // MARK: - Steps

    private var over: HeadStartMachine { HeadStartMachine(settings: settings, hold: nil, lastNumber: lastNumber) }

    private func step(at now: Moment) -> HoldStep? { hold.map { HoldStep($0, lastNumber: lastNumber, now: now) } }

    private func after(_ step: HoldStep) -> (machine: HeadStartMachine, effects: [Effect]) {
        (HeadStartMachine(settings: settings, hold: step.hold, lastNumber: step.lastNumber), step.effects)
    }

    private func pressing(_ start: HoldStart, at now: Moment) -> (machine: HeadStartMachine, effects: [Effect]) {
        after(HoldStep(
            Hold(start, at: now, language: settings.language), effects: step(at: now)?.abandoned ?? [], lastNumber: lastNumber, now: now
        ))
    }
}
