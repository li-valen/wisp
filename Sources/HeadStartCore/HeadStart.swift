/// Lets Wisp start before the user has finished talking: looks at the screen and asks Claude early once the words have rested, and
/// brings an app forward that was clearly named. `HeadStartMachine` decides, `HoldRun` carries it out for one press of the keys.
///
/// There can be two of them, as in Wisp: the keys may go down again while the last question still waits for its final words.
/// Call `pressed()`, `heard(_:)` with every live transcript, `voice(quietFor:)`, `released(lookingWith:)`, and then `answer(to:)` with
/// the final one. Call `drop()` when a hold ends in another way, and `stopAnswer()` whenever the answer is stopped or fails.
///
/// It only ever adds to what the app does anyway. Without it, or switched off, the app opens the connection, looks at the release
/// and asks once the words are there.
@MainActor
public final class HeadStart<Work: HeadStartWork> {
    /// The counters. Save them whenever `onRecord` is called.
    public private(set) var record: GuessRecord
    public var onRecord: ((GuessRecord) -> Void)?
    public var onTrouble: ((HeadStartTrouble) -> Void)?
    /// The setting. Switching it off takes back a guess and an app that are under way.
    public var isOn = true {
        didSet {
            guard !isOn else { return }
            drop()
            stopAnswer()
        }
    }

    private let work: Work
    private let clock: any HeadStartClock
    /// Counts from the next hold on.
    public var settings: HeadStartSettings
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

    // MARK: - The hold

    /// The keys went down. The question before goes on, in case this is only another app's shortcut. Switched off, nothing begins.
    public func pressed() {
        drop()
        // It would come to the front in the middle of something else.
        asked?.stopOpening()
        guard isOn else { return }
        hold = HoldRun(
            work: work, clock: clock, settings: settings, record: record, reports: HoldRun<Work>.Reports(
                count: { [weak self] in self?.count($0) }, trouble: { [weak self] in self?.onTrouble?($0) }
            )
        )
    }

    /// Whether something may go out early in the hold that is going on.
    public var mayGuess: Bool { hold != nil && work.canGuess && record.mayGuessAtAll }

    /// Whether Claude was asked just these words already, in the hold that is going on.
    public var isAsked: Bool { hold?.isAsked ?? false }

    /// The live transcript changed. Hand in all of it, not only what is new. Go on after the release until the final one is
    /// there, and say so: the last words often come then, and Claude can be asked as soon as they have rested.
    public func heard(_ transcript: String, afterRelease: Bool = false) {
        (afterRelease ? asked : hold)?.heard(transcript)
    }

    /// What `heard` got last has not changed for a while, and nothing more is on its way. Only call it if the recognizer knows. Not after the release:
    /// then the final transcript is as near.
    public func settled() { hold?.settled() }

    /// How long the user has not been heard talking, or nil while they can be heard. Call it whenever that may have changed, as
    /// often as you like. It keeps guesses from going out between two words.
    public func voice(quietFor: Duration?) { hold?.voice(quietFor: quietFor) }

    /// The keys are up. Call it at once, and not when the final transcript is there: what is on the screen now is what the
    /// question is about. `look` is the one that the app takes for that anyway.
    public func released(lookingWith look: (@MainActor () async throws -> Work.Look)? = nil) {
        stopAnswer()
        (asked, hold) = (hold, nil)
        asked?.released(lookingWith: look)
    }

    /// The hold was no question, or everything has to stop. Takes back whatever is under way and forgets it. The question before
    /// is not touched.
    public func drop() {
        hold?.end()
        hold = nil
    }

    // MARK: - The answer

    /// Ends the hold that was let go of, with the final transcript. Call `stopAnswer()` instead if it has no words. Nil when no hold
    /// had a head start, or when it was dropped: the question is then asked as always. Throws whatever kept the app from looking at
    /// the screen, and `CancellationError` only if the calling task was cancelled.
    public func answer(to words: String) async throws -> HeadStartAnswer<Work>? {
        switch try await settle(on: words) {
        case .early(let guess)?: return guess.answer().map(HeadStartAnswer.early)
        case .fresh(let look)?: return .fresh(look)
        case nil: return nil
        }
    }

    /// The question that was let go of is not to be answered, or its answer has to stop. If `answer(to:)` is still working on
    /// it, cancel the task that asked as well.
    public func stopAnswer() {
        asked?.end()
        asked = nil
    }

    package func settle(on words: String) async throws -> Settled<Work>? {
        try Task.checkCancellation()
        guard let asked, let settled = try await asked.settle(on: words) else { return nil }
        // By now the keys may be down for something else.
        if hold == nil { asked.openNamedApp() }
        return settled
    }

    private func count(_ change: (GuessRecord) -> GuessRecord) {
        record = change(record)
        onRecord?(record)
    }
}
