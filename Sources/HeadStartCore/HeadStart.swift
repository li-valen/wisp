/// Lets Wisp start before the user has finished talking: gets everything ready while the keys are down, and asks Claude early
/// once the words have rested. `HeadStartMachine` decides, `HoldRun` carries it out for one press of the keys.
///
/// There can be two of them, as in Wisp: the keys may go down again while the last question still waits for its final words.
/// Call `pressed()`, `heard(_:)` with every live transcript, `voice(isTalking:)`, `released()`, and then `answer(to:)` with
/// the final one. Call `drop()` when a hold ends in another way, and `stopAnswer()` whenever the answer is stopped or fails.
///
/// Switched off, it only opens the connection and finds the displays before the release, as Wisp does anyway.
@MainActor
public final class HeadStart<Work: HeadStartWork> {
    public typealias Look = Work.Look

    /// The counters. Save them whenever `onRecord` is called.
    public private(set) var record: GuessRecord
    public var onRecord: ((GuessRecord) -> Void)?
    public var onTrouble: ((HeadStartTrouble) -> Void)?

    private let work: Work
    private let clock: any HeadStartClock
    private var settings: HeadStartSettings
    /// The keys are down.
    private var hold: HoldRun<Work>?
    /// The keys are up, and this waits for the final words, or has got them.
    private var asked: HoldRun<Work>?

    var looksInMemory: Int { [hold, asked].filter { $0?.hasLookInMemory ?? false }.count }

    public init(
        work: Work, clock: any HeadStartClock = SystemClock(), settings: HeadStartSettings = .standard,
        record: GuessRecord = GuessRecord()
    ) {
        self.work = work
        self.clock = clock
        self.settings = settings
        self.record = record
    }

    /// The setting. Switching it off takes back a guess and an app that are under way.
    public var isOn: Bool {
        get { settings.isOn }
        set {
            guard newValue != isOn else { return }
            settings = HeadStartSettings(isOn: newValue, language: settings.language)
            [hold, asked].forEach { $0?.switched(on: newValue) }
        }
    }

    // MARK: - The hold

    /// The keys went down. The question before goes on, in case this is only another app's shortcut.
    public func pressed() {
        drop()
        // It would come to the front in the middle of something else.
        asked?.stopOpening()
        hold = HoldRun(
            work: work, clock: clock, settings: settings, mayGuess: record.mayGuess, reports: HoldRun<Work>.Reports(
                count: { [weak self] in self?.count($0) }, trouble: { [weak self] in self?.onTrouble?($0) }
            )
        )
    }

    /// The live transcript changed. Hand in all of it, not only what is new. Go on after the release until the final one is
    /// there, and say so: the last words often come then, and Claude can be asked as soon as they have rested.
    public func heard(_ transcript: String, afterRelease: Bool = false) {
        (afterRelease ? asked : hold)?.heard(transcript)
    }

    /// Whether the user can be heard talking right now. Call it whenever that may have changed, as often as you like. It keeps
    /// guesses from going out between two words.
    public func voice(isTalking: Bool) { hold?.voice(isTalking: isTalking) }

    /// The keys are up. Call it at once, and not when the final transcript is there: what is on the screen now is what the
    /// question is about.
    public func released() {
        stopAnswer()
        (asked, hold) = (hold, nil)
        asked?.released()
    }

    /// The hold was no question, or everything has to stop. Takes back whatever is under way and forgets it. The question before
    /// is not touched.
    public func drop() {
        hold?.end()
        hold = nil
    }

    // MARK: - The answer

    /// Ends the hold that was let go of, with the final transcript. Call `stopAnswer()` instead if it has no words. Throws
    /// whatever kept Wisp from looking at the screen, and `CancellationError` only if the calling task was cancelled.
    public func answer(to words: String) async throws -> HeadStartAnswer<Look> {
        switch try await settle(on: words) {
        case .early(let guess): return .early(EarlyAnswer(words: guess.words, look: guess.look, pieces: guess.pieces()))
        case .fresh(let look): return .fresh(look)
        }
    }

    /// The question that was let go of is not to be answered, or its answer has to stop. If `answer(to:)` is still working on
    /// it, cancel the task that asked as well.
    public func stopAnswer() {
        asked?.end()
        asked = nil
    }

    /// Looks at the screen for a question without a hold, such as one that was typed.
    public func lookNow() async throws -> Look {
        try Task.checkCancellation()
        work.findDisplays()
        return try await work.handingOver(try await work.look(isFirst: true))
    }

    package func settle(on words: String) async throws -> Settled<Look> {
        try Task.checkCancellation()
        guard let asked, let settled = try await asked.settle(on: words) else {
            // Somebody has dropped the hold, but the question is there, so it is answered.
            return .fresh(try await lookNow())
        }
        // By now the keys may be down for something else.
        if hold == nil { asked.openNamedApp() }
        return settled
    }

    private func count(_ change: (GuessRecord) -> GuessRecord) {
        record = change(record)
        onRecord?(record)
    }
}
