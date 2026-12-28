import AppKit
import Combine
import WispCanvas
import WispCore

/// "Do it for me", right after Wisp showed how: remembers what was shown, hangs up the slip, and writes the note that goes to
/// Claude with the person's words.
///
/// `Drawings` owns it, because the slip comes and goes with the marks. Only the person's words and a click on the slip start
/// anything here. What stands on a screen or in an answer never does.
@MainActor
final class Handover: ObservableObject {
    enum Offer: Equatable {
        case none
        /// Something was shown, and Wisp still talks about it.
        case coming
        /// Where the slip hangs, in AppKit global coordinates.
        case there(CGRect)
    }

    @Published private(set) var offer: Offer = .none
    var slip: CGRect? { if case let .there(frame) = offer { frame } else { nil } }

    /// Whether Wisp may act on this Mac. Without that there is no slip.
    var canAct: () -> Bool = { false }
    /// Called with what the slip says when it is clicked.
    var onAccept: ((String) -> Void)?
    /// Called once when the slip that hangs there now has gone, whatever took it away.
    var onGone: (() -> Void)?
    /// The control at a place on the desktop, if the list of the front window had one.
    var control: (CGPoint) -> CGRect? = { _ in nil }
    var place: () -> WorkPlace = WorkPlace.now
    var now: () -> ContinuousClock.Instant = { .now }
    /// How long the pointer has not moved. Asking for that needs no permission.
    var still: @Sendable () -> Duration = {
        .seconds(CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .mouseMoved))
    }
    /// As long as the marks.
    var linger: Duration = .seconds(20)
    /// The slip goes when the keys go down, and "yes, go ahead" is only known some seconds later.
    private static let answerTime: Duration = .seconds(10)

    /// The question that is being answered, or the last one.
    private struct Question {
        /// For a handover, those of the question that it is about.
        var words = ""
        /// Whether its answer can be handed over. Not that of a check of a proof, LaTeX or hints, and not one about a board.
        var counts = false
        /// Nil for any question that hands over nothing.
        var scope: HandoverScope?
        /// Where the person was when the first thing was shown.
        var place = WorkPlace()
        var marks: [ShownMark] = []
        var hasActed = false
        var hasClickedSlip = false
        /// They clicked something else since it was shown, so they are doing it themselves.
        var isDoneByHand = false
        /// Only for a handover.
        var task: HandoverTask?

        /// Whether the answer only explained, and on something that could be used. Text that was underlined is there to be read.
        var hasShown: Bool { counts && !hasActed && marks.contains { $0.kind != .text } }
    }

    private var question = Question()
    private var shown: (how: ShownHow, place: WorkPlace)?
    private var hasClickedSlip = false
    private var slipWentAt: ContinuousClock.Instant?
    private var hiding: Task<Void, Never>?

    // MARK: - The words

    /// How much of what was shown these words hand over. Nil if they are a question like any other. Changes nothing.
    func takes(_ words: String) -> HandoverScope? {
        guard let shown, shown.how.isFresh(at: now()) else { return nil }
        let isOffered = slip != nil || slipWentAt.map { $0.duration(to: now()) < Self.answerTime } ?? false
        return HandoverWords.scope(of: words, after: !shown.how.isHowTo ? .marked : isOffered ? .offered : .howTo)
    }

    /// What Claude has to know with these words, if they hand something over. It changes nothing, so it can be asked for a question that
    /// may never go out: what was shown is only used up by `begin`.
    func note(for words: String) -> String? {
        guard let scope = takes(words), let shown else { return nil }
        return HandoverNote.text(for: shown.how, scope: scope, isElsewhere: place().hasLeft(shown.place))
    }

    // MARK: - One answer

    /// Call it when a question goes to Claude, once its note is written.
    /// - Parameters:
    ///   - isHandover: Whether it went with the note.
    ///   - counts: Whether what is shown for it can be handed over in turn.
    func begin(_ words: String, isHandover: Bool = false, counts: Bool = true) {
        takeAway()
        let scope = isHandover ? takes(words) : nil
        if scope == nil { shown = nil }
        question = Question(
            words: shown?.how.question ?? words, counts: counts, scope: scope, hasClickedSlip: hasClickedSlip,
            task: scope == nil ? nil : HandoverTask()
        )
        (hasClickedSlip, slipWentAt) = (false, nil)
    }

    /// The answer showed something on a screen.
    func show(_ command: DrawCommand, at area: CGRect) {
        guard question.counts, let (label, kind) = command.shown else { return }
        // Only now, because looking for the window takes a moment, and no question waits for that.
        if question.marks.isEmpty { question.place = place() }
        let middle = CGPoint(x: area.midX, y: area.midY)
        question.marks += [ShownMark(label: label, area: area, kind: kind, control: control(middle))]
        guard offer == .none, question.hasShown, question.scope == nil, !question.isDoneByHand, canAct(),
              HowTo.isAsked(in: question.words) else { return }
        offer = .coming
    }

    /// The rest of the answer waits until the person asks for it. So it helps with a problem, and nothing of it is for Wisp to do.
    func holdsBack() {
        question.counts = false
        takeAway()
    }

    /// Call it before the first step of a task. An answer that acts is no explanation, and nothing of Wisp's may be in the way.
    func willAct() {
        question.hasActed = true
        takeAway()
    }

    /// Call it with every answer that is remembered, also with the spoken part of one that was cut off.
    func answered(_ answer: String) {
        guard !answer.isEmpty, question.hasShown else { return }
        let labels = question.marks.map(\.label)
        shown = (ShownHow(question: question.words, answer: answer, labels: labels, app: question.place.app, at: now()), question.place)
    }

    /// Call it when the voice is done. Offers the slip, clear of everything drawn on these screens, of these frames and of the pointer.
    /// - Parameter hasBoard: Whether the answer drew on a board, too. Then it explains something, and only the words hand it over.
    func voiceEnded(on displays: [Display], with screens: [DrawnScreen], clearOf others: [CGRect], pointer: CGPoint, hasBoard: Bool = false, companion: CGRect? = nil) {
        // After one step the next one can follow. All of it is only handed over once.
        if question.scope == .all, !question.hasShown { shown = nil }
        guard offer == .coming, canAct(), !hasBoard, !place().hasLeft(question.place) else { return takeAway() }
        let inks = screens.compactMap(MarkInk.init)
        let spot = SlipPlacement.frame(
            for: question.marks, on: displays, clearOf: others, pointer: pointer, companion: companion,
            ink: { area in inks.reduce(0) { $0 + $1.covered(in: area) } }, words: { area in screens.reduce(0) { $0 + $1.words(in: area) } }
        )
        guard let spot else { return takeAway() }
        offer = .there(spot)
        hiding = Task { [weak self, linger] in
            // Sleeping only fails when the slip was taken away before.
            do { try await Task.sleep(for: linger) } catch { return }
            self?.takeAway()
        }
    }

    func forget() {
        takeAway()
        shown = nil
    }

    // MARK: - The slip

    func takeAway() {
        hiding?.cancel()
        guard offer != .none else { return }
        let (wasThere, onGone) = (slip != nil, onGone)
        self.onGone = nil
        if wasThere { slipWentAt = now() }
        offer = .none
        if wasThere { onGone?() }
    }

    /// The slip was clicked. However old it is: Claude gets new pictures, and the note only if what was shown still counts.
    func accept() {
        guard slip != nil else { return }
        takeAway()
        hasClickedSlip = true
        onAccept?(HandoverWords.onTheSlip)
    }

    /// The user clicked something that is not Wisp's, since the first thing was shown. They are doing it themselves, and whatever
    /// opens there must not be under a slip. The words still work.
    func clickedElsewhere() {
        guard offer != .none else { return }
        question.isDoneByHand = true
        takeAway()
        slipWentAt = nil
    }

    /// Another app came to the front, so the slip would hang beside something else. It does not come back.
    func appActivated(_ app: pid_t) {
        guard app != question.place.process else { return }
        takeAway()
    }

    // MARK: - While Claude works on it

    /// Every reply of a task goes through here. After a click on the slip, the first step waits for the hand to rest, because the
    /// engine stops when the mouse moves.
    /// - Parameter isFirst: The first one counts from the start: a task that was stopped for this question is only over by now, and what
    ///   its last command came to must not count here.
    func reading(_ reply: AsyncThrowingStream<String, Error>, isFirst: Bool, before mark: String) -> AsyncThrowingStream<String, Error> {
        question.task = question.task.map { isFirst ? HandoverTask() : $0.replyBegan() }
        guard question.hasClickedSlip else { return reply }
        question.hasClickedSlip = false
        return RestingHand.hold(reply, before: mark) { [still] in try await RestingHand.wait(on: ContinuousClock(), still: still) }
    }

    func replyEnded() { question.task = question.task?.replyEnded() }

    /// A command was carried out, or failed on the way.
    func tried(hasWorked: Bool) { question.task = question.task?.tried(hasWorked: hasWorked) }

    /// True while Claude would report the success of a handover in which nothing was carried out. That is not spoken.
    var isOnlyClaim: Bool { question.task?.isOnlyClaim ?? false }

    /// What Wisp has to add to the answer to a handover in which nothing was carried out.
    func ending(after answer: String) -> String? { question.task?.ending(after: answer) }
}

extension Drawings {
    /// The voice is done, so the slip may come.
    func offerToDoIt() {
        let others = boards.map(\.frame) + windowFrames
        handover.voiceEnded(on: displays(), with: allMarked, clearOf: others, pointer: pointer(), hasBoard: answer.drawnID != nil, companion: answer.rest)
    }
}
