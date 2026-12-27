import Combine
import Foundation

/// What stands on a slip of paper beside the ember: the sentences of an answer when nobody could hear them, one after the other and each
/// long enough to read, and before that the person's own words while Wisp thinks.
///
/// `Speaker` owns it, so whatever pauses or stops the voice does the same to the paper.
@MainActor
final class WrittenVoice: ObservableObject {
    /// Every slip is a thing of its own. A new one takes the place of the old one, and none ever grows.
    struct Slip: Equatable, Identifiable {
        let id = UUID()
        let text: SlipText
        /// These are the words of the person, as Wisp understood them.
        var isQuestion = false
    }

    private enum Stage {
        case empty
        /// The question is only shown if the answer lets wait for itself. For one that is there at once it would only flicker.
        case heard(String)
        case question
        case reading(SlipText)
        /// All of it was read. The last sentence stays a while for whoever looked elsewhere, and nothing waits for that.
        case read
    }

    private enum Pace {
        static let question: Duration = .milliseconds(250)
        static let last: Duration = .seconds(3)
    }

    @Published private(set) var slip: Slip?
    /// Called when everything was read.
    var onRead: (() -> Void)?
    /// Called with each sentence, for VoiceOver.
    var onWrite: ((String) -> Void)?
    var clock: any Clock<Duration> = ContinuousClock()
    /// Ends when the slip "Do it for me" hangs there, see `AppState.connectVoice`.
    var makingWay: AnyCancellable?

    private var stage = Stage.empty { didSet { wait() } }
    private var row: [SlipText] = []
    private var words: [Substring] = []
    private var isPaused = false
    /// Nobody reads well while the slip flies along with the ember, so this comes on top for one sentence.
    private var flight: Duration = .zero
    private var waiting: Task<Void, Never>?

    var isReading: Bool { if case .reading = stage { true } else { false } }

    // MARK: - The question

    /// - Parameter question: What the person said, as it was understood.
    func show(heard question: String) {
        if case .empty = stage { stage = .heard(question) }
    }

    /// The first word of the answer is here.
    func answerBegins() {
        switch stage {
        case .heard, .question: clear()
        case .empty, .reading, .read: break
        }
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

    /// The ember flies off, and the slip with it.
    func flies(for seconds: Double) {
        guard seconds > 0 else { return }
        flight = .seconds(seconds)
        if isReading { wait() }
    }

    func pause() {
        isPaused = true
        waiting?.cancel()
    }

    func resume() {
        guard isPaused else { return }
        isPaused = false
        if !isReading, !row.isEmpty { turn() } else { wait() }
    }

    func stop() {
        (row, words, isPaused, flight) = ([], [], false, .zero)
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
        slip = Slip(text: next)
        stage = .reading(next)
    }

    private func clear() {
        stage = .empty
        if slip != nil { slip = nil }
    }

    private func wait() {
        waiting?.cancel()
        guard !isPaused else { return }
        switch stage {
        case .empty, .question: return
        case let .heard(question): after(Pace.question) { $0.putUp(question) }
        case let .reading(text):
            after(text.readingTime + flight) { $0.turn() }
            flight = .zero
        case .read: after(Pace.last) { $0.clear() }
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
