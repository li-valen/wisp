import Combine
import Foundation

/// What stands on a slip of paper beside the ember: the sentences of an answer when nobody could hear them, one after the other and each
/// long enough to read, what the voice says while there is nothing else to see (`Captions`), and before that the person's own words while
/// Wisp thinks.
///
/// `Speaker` owns it, so whatever pauses or stops the voice does the same to the paper.
@MainActor
final class WrittenVoice: ObservableObject {
    /// Every slip is a thing of its own. A new one takes the place of the old one, and none ever grows.
    struct Slip: Equatable, Identifiable {
        var id = UUID()
        let text: SlipText
        /// These are the words of the person, as Wisp understood them, or what goes on while they wait.
        var isQuestion = false
        /// Somebody else uses the Mac. Whoever has hidden the companion has to see that as well.
        var isTask = false
        /// The voice says them right now, see `Captions`.
        var isCaption = false
    }

    private enum Stage {
        case empty
        /// The question is only shown if the answer lets wait for itself. For one that is there at once it would only flicker.
        case heard(String)
        case question
        /// It stands there until the voice is past it.
        case caption
        case reading(SlipText)
        /// All of it was read, or heard. The last sentence stays a while for whoever looked elsewhere, and nothing waits for that.
        case read
        /// Somebody else has Wisp do this. It says so until that is over, because nobody hears anything of it.
        case task(SlipText)
    }

    private enum Pace {
        static let question: Duration = .milliseconds(250)
        static let last: Duration = .seconds(3)
        /// The same for whoever has heard it as well.
        static let lastCaption: Duration = .milliseconds(1500)
    }

    @Published private(set) var slip: Slip?
    /// Called when everything was read.
    var onRead: (() -> Void)?
    /// Called when the next slip is there.
    var onTurn: (() -> Void)?
    /// Called with each sentence, for VoiceOver.
    var onWrite: ((String) -> Void)?
    var clock: any Clock<Duration> = ContinuousClock() { didSet { time = clock.stopwatch() } }
    /// Ends when the slip "Do it for me" hangs there, see `AppState.connectVoice`.
    var makingWay: AnyCancellable?

    private var stage = Stage.empty { didSet { wait() } }
    private var row: [SlipText] = []
    private var words: [Substring] = []
    private var isPaused = false
    /// All times are on this one.
    private lazy var time = clock.stopwatch()
    /// When the ember is there. Nobody reads well while the slip flies along with it, so that time does not count.
    private var landing: Duration = .zero
    /// When the slip has stood there for long enough.
    private var due: Duration = .zero
    private var waiting: Task<Void, Never>?

    var isReading: Bool { if case .reading = stage { true } else { false } }
    /// What has not been read to its end. The first of it stands there if `isReading`.
    var unread: [String] { (now.map { [$0.words] } ?? []) + row.map(\.words) }
    private var now: SlipText? { if case let .reading(text) = stage { text } else { nil } }

    // MARK: - The question

    /// - Parameter question: What the person said, as it was understood.
    func show(heard question: String) {
        if case .empty = stage { stage = .heard(question) }
    }

    /// What goes on takes the place of their words, see `LongWait`. It is theirs alone to read, like those, and goes with the first word of the answer.
    func show(work words: String) {
        switch stage {
        case .empty, .heard, .question:
            slip = SlipText.pieces(of: words).first.map { Slip(text: $0, isQuestion: true) }
            stage = .question
        case .caption, .reading, .read, .task: break
        }
    }

    /// The first word of the answer is here.
    func answerBegins() {
        switch stage {
        case .heard, .question: clear()
        case .empty, .caption, .reading, .read, .task: break
        }
    }

    // MARK: - A task for somebody else

    var task: SlipText? { if case let .task(text) = stage { text } else { nil } }

    /// - Parameter text: Who wants it, and what. Nil takes it away.
    func show(task text: SlipText?) {
        if let text { stage = .task(text) } else if task != nil { clear() }
    }

    // MARK: - What the voice says

    /// Stands there at once, in the place of what was there. Never in the place of the slip that says who uses the Mac.
    func putUp(caption text: SlipText) {
        guard !isReading, task == nil else { return }
        slip = Slip(text: text, isCaption: true)
        stage = .caption
    }

    /// The voice has nothing more to say.
    func captionWasHeard() {
        if case .caption = stage { stage = .read }
    }

    func takeDownCaption() {
        if slip?.isCaption == true { clear() }
    }

    // MARK: - The answer

    /// Writes this after everything that waits already.
    func add(_ sentence: String) {
        answerBegins()
        words += sentence.split(whereSeparator: \.isWhitespace).map { Substring($0) }
        row += SlipText.pieces(of: sentence)
        onWrite?(sentence)
        if !isReading, !isPaused { turn() }
    }

    /// Whether these words stood here for this answer, or will.
    func hasSaid(_ text: String) -> Bool {
        let wanted = text.split(whereSeparator: \.isWhitespace)
        guard !wanted.isEmpty, wanted.count <= words.count else { return false }
        return (0 ... words.count - wanted.count).contains { words[$0 ..< $0 + wanted.count].elementsEqual(wanted) }
    }

    /// Something that can be clicked comes to where the last sentence still stands.
    func makeWay() {
        if case .read = stage { clear() }
    }

    /// The ember flies off, and the slip with it. A flight that is not over yet ends here, and only what was flown of it counts.
    func flies(for seconds: Double) {
        guard seconds > 0 else { return }
        let (now, last) = (time(), landing)
        landing = now + .seconds(seconds)
        due += landing - max(now, last)
        if isReading { wait() }
    }

    func pause() {
        isPaused = true
        waiting?.cancel()
    }

    func resume() {
        guard isPaused else { return }
        isPaused = false
        // Whoever pressed a key looked elsewhere, so the slip gets all of its time once more.
        if case let .reading(text) = stage { begin(text) } else if !row.isEmpty { turn() } else { wait() }
    }

    func stop() {
        (row, words, isPaused, landing) = ([], [], false, .zero)
        clear()
    }

    // MARK: - One after the other

    private func turn() {
        guard let next = row.first else {
            stage = .read
            onRead?()
            return
        }
        row.removeFirst()
        // When the Mac is muted, the sentence that was being said stands there already.
        let isThere = slip?.isCaption == true && slip?.text == next
        begin(next)  // before the slip, so that whoever hears of that knows already which words these are
        slip = Slip(id: isThere ? slip?.id ?? UUID() : UUID(), text: next)
        onTurn?()
    }

    private func begin(_ text: SlipText) {
        due = max(time(), landing) + text.readingTime
        stage = .reading(text)
    }

    private func clear() {
        stage = .empty
        if slip != nil { slip = nil }
    }

    private func wait() {
        waiting?.cancel()
        guard !isPaused else { return }
        switch stage {
        case .empty, .question, .caption: return
        case let .heard(question): after(Pace.question) { $0.putUp(question) }
        case .reading: after(due - time()) { $0.turn() }
        case .read: after(slip?.isCaption == true ? Pace.lastCaption : Pace.last) { $0.clear() }
        case let .task(text):
            let now = slip?.text, sign = text.sign
            if now == text {
                if let sign { after(text.readingTime + Pace.last) { $0.slip = Slip(text: sign, isQuestion: true, isTask: true) } }
            } else if now == nil || now != sign {
                after(Pace.question) {
                    $0.slip = Slip(text: text, isQuestion: true, isTask: true)
                    $0.wait()
                }
            }
        }
    }

    private func putUp(_ question: String) {
        slip = SlipText.question(question).map { Slip(text: $0, isQuestion: true) }
        stage = .question
    }

    private func after(_ time: Duration, _ act: @escaping @MainActor (WrittenVoice) -> Void) {
        waiting = Task { [weak self, clock] in
            // Sleeping only fails when it was cancelled, and it can end normally although the cancellation came first.
            do { try await clock.sleep(for: time) } catch { return }
            if !Task.isCancelled, let self { act(self) }
        }
    }
}

private extension Clock where Duration == Swift.Duration {
    /// The time since now, on a clock whose own instants nobody else can read.
    func stopwatch() -> () -> Duration {
        let start = now
        return { start.duration(to: now) }
    }
}
