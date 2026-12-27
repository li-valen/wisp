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
    /// Where the slip hangs, in AppKit global coordinates. Nil while there is none.
    @Published private(set) var slip: CGRect?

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

        /// Whether the answer only explained, on a screen.
        var hasShown: Bool { !marks.isEmpty && !hasActed }
    }

    private var question = Question()
    private var shown: ShownHow?
    private var hasClickedSlip = false
    private var hiding: Task<Void, Never>?
    private var replies: AnyCancellable?

    // MARK: - One answer

    /// How much of what was shown these words hand over. Nil if they are a question like any other.
    func takes(_ words: String) -> HandoverScope? {
        guard let shown, shown.isFresh(at: now()) else { return nil }
        return HandoverWords.scope(of: words)
    }

    /// Call it when a question goes to Claude. Returns the note that has to go with it, if it is a handover.
    func begin(_ words: String) -> String? {
        takeAway()
        let scope = takes(words)
        if scope == nil { shown = nil }
        question = Question(words: shown?.question ?? words, scope: scope, app: frontApp(), hasClickedSlip: hasClickedSlip)
        hasClickedSlip = false
        guard let scope, let shown else { return nil }
        return HandoverNote.text(for: shown, scope: scope)
    }

    /// The answer showed something on a screen.
    func show(_ command: DrawCommand, at area: CGRect) {
        guard let (label, kind) = command.shown else { return }
        question.marks += [ShownMark(label: label, area: area, kind: kind)]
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

    /// Call it when the voice is done. Offers the slip, clear of everything drawn on these screens and of these frames.
    func voiceEnded(on displays: [Display], with screens: [DrawnScreen], clearOf others: [CGRect]) {
        // After one step the next one can follow. All of it is only handed over once.
        if question.scope == .all, !question.hasShown { shown = nil }
        guard canAct(), question.scope == nil, question.hasShown, question.marks.contains(where: { $0.kind != .text }),
              HowTo.isAsked(in: question.words) else { return }
        let inks = screens.compactMap(MarkInk.init)
        slip = SlipPlacement.frame(for: question.marks, on: displays, clearOf: others) { place in
            inks.reduce(0) { $0 + $1.covered(in: place) }
        }
        hiding = Task { [weak self, linger] in
            // Sleeping only fails when the slip was taken away before.
            do { try await Task.sleep(for: linger) } catch { return }
            self?.takeAway()
        }
    }

    /// True for a handover in which no step was carried out. Wisp then says so, whatever Claude says.
    var isLeftUndone: Bool { question.scope != nil && !question.hasActed }

    func forget() {
        takeAway()
        shown = nil
    }

    // MARK: - The slip

    func takeAway() {
        hiding?.cancel()
        if slip != nil { slip = nil }
    }

    /// The slip was clicked.
    func accept() {
        guard slip != nil else { return }
        takeAway()
        hasClickedSlip = true
        onAccept?(HandoverWords.onTheSlip)
    }

    /// Somebody who clicks what was shown does it themselves, and the menu that opens there must not be under the slip.
    func clicked(at place: CGPoint) {
        if question.marks.contains(where: { $0.area.contains(place) }) { takeAway() }
    }

    /// After a click on the slip, the first step of the reply waits for the hand to rest, because the engine stops when the mouse
    /// moves. Any other reply goes through as it is.
    func resting(_ reply: AsyncThrowingStream<String, Error>, before mark: String) -> AsyncThrowingStream<String, Error> {
        guard question.hasClickedSlip else { return reply }
        question.hasClickedSlip = false
        return RestingHand.hold(reply, before: mark) { [still] in try await RestingHand.wait(on: ContinuousClock(), still: still) }
    }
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
