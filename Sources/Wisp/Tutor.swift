import Combine
import CoreGraphics
import WispCore
import WispHandsCore

/// Holds back the later rungs of an answer until the person asks for them.
///
/// The words that may be told now pass through. The rest stays in `ladder`, which nothing else reads: neither the last answer
/// nor a board, a log or VoiceOver gets to see it. It goes on arriving while the person thinks, talks or asks for more.
@MainActor
final class Tutor: ObservableObject {
    /// What the companion and the panel show of the ladder.
    struct Offer: Equatable {
        /// How many rungs can be asked for.
        var left = 0
        /// There is more than those: it still arrives, or it was cut off.
        var isMoreToCome = false

        /// The last part finishes the problem, so it is no hint any more.
        var isOnlySolution: Bool { left == 1 && !isMoreToCome }
    }

    /// The answer that is arriving.
    private enum Arrival {
        /// Everything passes, and a stray `@hold` is dropped.
        case open
        /// The first rung is told as it comes. Whether there was anything of it yet.
        case first(hasBegun: Bool)
        /// The rest goes to the ladder.
        case later
    }

    /// What a ladder is about, as far as Wisp can tell.
    private struct Subject {
        var question = ""
        var window: CGWindowID?
        /// When something of it was told last.
        var toldAt = ContinuousClock.now
    }

    private enum Limit {
        /// "I'm stuck" is about the last hint for this long.
        static let anew: Duration = .seconds(5 * 60)
        /// "Another hint" for this long, because it says so.
        static let goingOn: Duration = .seconds(20 * 60)
        /// A second click within this time belongs to the first.
        static let doubleClick: Duration = .milliseconds(500)
        static let poll: Duration = .milliseconds(30)
    }

    @Published private(set) var offer = Offer()
    /// What was written in the last answer and not told yet. It stays until something of the next answer is here.
    private(set) var ladder: HintLadder? {
        didSet {
            let new = Offer(left: ladder?.left ?? 0, isMoreToCome: ladder.map { $0.isArriving || $0.isCut } ?? false)
            if new != offer { offer = new }
        }
    }
    /// The lines of the rung that is being told, as far as they were not told yet.
    private(set) var untold: [String] = []

    private var arrival = Arrival.open
    private var splitter = HoldSplitter()
    /// Reads the rest of the answer in the background.
    private var reading: Task<Void, Never>?
    /// A question is on its way, and nothing of its answer is here.
    private var isUnanswered = false
    /// The answer was refused, and somebody may be waiting for more of it.
    private(set) var isTakenBack = false
    private var asked = Subject()
    private var subject = Subject()
    private var pressedAt: ContinuousClock.Instant?

    private let window: () -> CGWindowID?
    private let now: () -> ContinuousClock.Instant

    init(window: @escaping () -> CGWindowID? = FrontWindow.number, now: @escaping () -> ContinuousClock.Instant = { .now }) {
        self.window = window
        self.now = now
    }

    /// The question that the ladder belongs to.
    var question: String { subject.question }

    // MARK: - One answer

    /// What Claude has to know before the next question, if anything. Asking for it changes nothing.
    func note(isOn: Bool, for question: String) -> String? {
        TutorNote.text(isOn: wantsHints(isOn, question), before: ladder)
    }

    /// Whoever asks for the answer gets all of it, also with the mode on.
    private func wantsHints(_ isOn: Bool, _ question: String) -> Bool { isOn && TutorWords.wish(in: question)?.isForAll != true }

    /// Starts the answer to a question for Claude. What was still arriving is cut off, because Claude writes one answer at a time.
    func begin(isOn: Bool, for question: String) {
        cut()
        (isUnanswered, isTakenBack) = (true, false)
        // Without hints nothing is held back, and a question must not wait while the window is looked up for nothing.
        guard wantsHints(isOn, question) else { return }
        arrival = .first(hasBegun: false)
        asked = Subject(question: question, window: window())
    }

    /// Takes the next piece of the answer and returns the part of it that is for now.
    func words(in piece: String) -> String {
        if isUnanswered, !piece.isEmpty { (isUnanswered, ladder) = (false, nil) }
        let (next, pieces) = splitter.appending(piece)
        splitter = next
        return pieces.map(told).joined()
    }

    /// The first rung is over, so nothing that still arrives is for now.
    var isHolding: Bool { if case .later = arrival { true } else { false } }

    /// Everything that is for now is here. Returns the last words of it, and reads on if something is held back.
    func finish(readingOn rest: AsyncThrowingStream<String, Error>, onFailure: @escaping @MainActor (Error) -> Void) -> String {
        guard isHolding else { return ended { $0.arrived() } }
        reading = Task { [weak self] in
            do {
                for try await piece in rest {
                    try Task.checkCancellation()  // a newer answer may be on its way
                    _ = self?.words(in: piece)
                }
                try Task.checkCancellation()
                _ = self?.ended { $0.arrived() }
            } catch {
                guard !Task.isCancelled else { return }  // whatever cancelled it has seen to the ladder
                _ = self?.ended { $0.cut() }
                onFailure(error)
            }
        }
        return ""
    }

    private func ended(_ end: (HintLadder) -> HintLadder) -> String {
        let words = splitter.finish().map(told).joined()
        if isHolding { ladder = ladder.map(end).flatMap { $0.hasUnheard ? $0 : nil } }
        (arrival, splitter, reading) = (.open, HoldSplitter(), nil)
        return words
    }

    /// The voice was stopped. What is held back goes on arriving, because the person may ask for it now. Returns what is left of
    /// the rung that was being told, so that its lines still get on the board.
    func stopped() -> String {
        if reading == nil {
            cut()
            isUnanswered = false
        }
        defer { untold = [] }
        return untold.map { $0 + "\n" }.joined()
    }

    /// The answer was taken back, and with it what is held back of it. A ladder from before stays.
    func withdraw() {
        guard !isUnanswered else { return }
        close()
        isTakenBack = true
    }

    /// Stops the rest of the answer. The whole rungs that are here stay.
    func cut() {
        reading?.cancel()
        (reading, arrival, splitter) = (nil, .open, HoldSplitter())
        if ladder?.isArriving == true { ladder = ladder?.cut() }
    }

    /// Forgets what was held back.
    func close() {
        cut()
        (ladder, isUnanswered, untold) = (nil, false, [])
    }

    private func told(_ piece: HoldPiece) -> String {
        switch (arrival, piece) {
        case let (.open, .text(text)): return text
        case (.open, .hold), (.first(hasBegun: false), .hold): return ""
        case let (.first(hasBegun), .text(text)):
            arrival = .first(hasBegun: hasBegun || !text.allSatisfy(\.isWhitespace))
            return text
        case (.first, .hold):
            (arrival, ladder, subject) = (.later, HintLadder(), asked)
            subject.toldAt = now()
            return "\n"  // so that its last sentence does not wait for more
        case let (.later, .text(text)):
            ladder = ladder?.adding(text)
            return ""
        case (.later, .hold):
            ladder = ladder?.endingRung()
            return ""
        }
    }

    // MARK: - When more is asked for

    /// Whether a wish is about the ladder. When in doubt it is not: Claude looks at the screen and knows how much was heard, and a
    /// hint for the last problem would be of no use for this one.
    /// - Parameter goesOn: The sentence itself says that it is about the last hint.
    func answers(goesOn: Bool) -> Bool {
        guard let ladder, ladder.left > 0 || ladder.isArriving else { return false }
        let age = subject.toldAt.duration(to: now())
        return goesOn ? age < Limit.goingOn : age < Limit.anew && window() == subject.window
    }

    /// Whether to act on a click. A double click is one wish.
    func takesPress() -> Bool {
        if let pressedAt, pressedAt.duration(to: now()) < Limit.doubleClick { return false }
        pressedAt = now()
        return offer.left > 0
    }

    /// Whether only the last part is left. Waits until that is certain.
    func isAtSolution() async throws -> Bool {
        while let ladder, ladder.left == 0, ladder.isArriving {
            try await Task.sleep(for: Limit.poll)
            try Task.checkCancellation()
        }
        return offer.isOnlySolution
    }

    /// Goes on to the next rung as soon as all of it is here. From then on it counts as heard, so tell it at once.
    /// Returns nil when there is no other. A hint is something to say: what it would do on the Mac is left out for good.
    func next() async throws -> String? {
        while let ladder {
            if let (rest, rung) = ladder.next() {
                self.ladder = rest.hasUnheard ? rest : nil
                untold = HandsSplitter.words(in: rung).split(whereSeparator: \.isNewline).map(String.init)
                (subject.toldAt, subject.window) = (now(), window())
                return rung
            }
            guard ladder.isArriving else { return nil }
            try await Task.sleep(for: Limit.poll)
            try Task.checkCancellation()
        }
        if isTakenBack { throw ClaudeError.refused }
        return nil
    }

    /// The first of the `untold` lines is told now.
    func toldLine() { untold = Array(untold.dropFirst()) }
}
