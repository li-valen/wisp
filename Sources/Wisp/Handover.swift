import AppKit
import Combine
import WispCanvas
import WispCore

/// Something that an answer showed on a screen.
struct ShownMark: Equatable {
    enum Kind { case point, mark, text }

    let label: String
    /// On the desktop, with the room that `DrawnScreen.area(of:)` leaves around it.
    let area: CGRect
    /// The companion only flies to a point. An underlined text is there to be read, and nothing that could be done.
    let kind: Kind

    /// Without that room.
    var place: CGRect { area.insetBy(dx: DrawnScreen.labelRoom, dy: DrawnScreen.labelRoom) }
}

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
    var frontApp: () -> String? = { NSWorkspace.shared.frontmostApplication?.localizedName }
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
        /// Nil for any question that hands over nothing.
        var scope: HandoverScope?
        var app: String?
        var marks: [ShownMark] = []
        var hasActed = false
        var hasClickedSlip = false
        /// They clicked something else since it was shown, so they are doing it themselves.
        var isDoneByHand = false
        /// Only for a handover.
        var task: HandoverTask?

        /// Whether the answer only explained, and on something that could be used. Text that was underlined is there to be read.
        var hasShown: Bool { !hasActed && marks.contains { $0.kind != .text } }
    }

    private var question = Question()
    private var shown: ShownHow?
    private var hasClickedSlip = false
    private var slipWentAt: ContinuousClock.Instant?
    private var hiding: Task<Void, Never>?
    private var replies: AnyCancellable?

    // MARK: - One answer

    /// How much of what was shown these words hand over. Nil if they are a question like any other.
    func takes(_ words: String) -> HandoverScope? {
        guard let shown, shown.isFresh(at: now()) else { return nil }
        let isOffered = slip != nil || slipWentAt.map { $0.duration(to: now()) < Self.answerTime } ?? false
        return HandoverWords.scope(of: words, after: !shown.isHowTo ? .marked : isOffered ? .offered : .howTo)
    }

    /// Call it when a question goes to Claude. Returns the note that has to go with it, if it is a handover.
    func begin(_ words: String) -> String? {
        takeAway()
        let scope = takes(words)
        if scope == nil { shown = nil }
        question = Question(
            words: shown?.question ?? words, scope: scope, app: frontApp(), hasClickedSlip: hasClickedSlip,
            task: scope == nil ? nil : HandoverTask()
        )
        (hasClickedSlip, slipWentAt) = (false, nil)
        guard let scope, let shown else { return nil }
        return HandoverNote.text(for: shown, scope: scope)
    }

    /// The answer showed something on a screen.
    func show(_ command: DrawCommand, at area: CGRect) {
        guard let (label, kind) = command.shown else { return }
        question.marks += [ShownMark(label: label, area: area, kind: kind)]
        guard offer == .none, question.hasShown, question.scope == nil, !question.isDoneByHand, canAct(),
              HowTo.isAsked(in: question.words) else { return }
        offer = .coming
    }

    /// Call it before the first step of a task. An answer that acts is no explanation, and nothing of Wisp's may be in the way.
    func willAct() {
        question.hasActed = true
        takeAway()
    }

    /// Takes over every answer that is remembered, also the spoken part of one that was cut off.
    func follow(_ answers: some Publisher<String, Never>) {
        replies = answers.sink { [weak self] in self?.answered($0) }
    }

    func answered(_ answer: String) {
        guard !answer.isEmpty, question.hasShown else { return }
        shown = ShownHow(question: question.words, answer: answer, labels: question.marks.map(\.label), app: question.app, at: now())
    }

    /// Call it when the voice is done. Offers the slip, clear of everything drawn on these screens, of these frames and of the pointer.
    func voiceEnded(on displays: [Display], with screens: [DrawnScreen], clearOf others: [CGRect], pointer: CGPoint) {
        // After one step the next one can follow. All of it is only handed over once.
        if question.scope == .all, !question.hasShown { shown = nil }
        guard offer == .coming, canAct() else { return takeAway() }
        let inks = screens.compactMap(MarkInk.init)
        let place = SlipPlacement.frame(for: question.marks, on: displays, clearOf: others, pointer: pointer) { place in
            inks.reduce(0) { $0 + $1.covered(in: place) }
        }
        guard let place else { return takeAway() }
        offer = .there(place)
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
        if slip != nil { slipWentAt = now() }
        if offer != .none { offer = .none }
    }

    /// Returns when there is no slip, at once if there is none. Cancelling the task ends it too.
    func slipWent() async {
        for await offer in $offer.values where offer == .none { return }
    }

    /// The slip was clicked.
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

    // MARK: - While Claude works on it

    /// Every reply of a task goes through here. After a click on the slip, the first step waits for the hand to rest, because the
    /// engine stops when the mouse moves.
    func reading(_ reply: AsyncThrowingStream<String, Error>, before mark: String) -> AsyncThrowingStream<String, Error> {
        question.task = question.task?.replyBegan()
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

private extension DrawCommand {
    /// The label and kind of a mark on a screen. Nil for a line on a board.
    var shown: (String, ShownMark.Kind)? {
        switch self {
        case let .point(_, label, _): return (label, .point)
        case let .circle(_, label, _), let .box(_, label, _), let .arrow(_, _, label, _), let .step(_, _, label, _): return (label, .mark)
        case let .underline(_, _, label, _): return (label, .text)
        case .board, .node, .edge, .group, .bar, .dot, .axis, .col, .item, .focus, .clear: return nil
        }
    }
}
