import SwiftUI
import WispCanvas
import WispCore
import WispMath
import WispVisuals

/// A click on a part of a board asks to hear more about it. The part gets a thin line around it at once, which goes with the answer.
///
/// Only something with a name on a board that stands still can be asked about: a click on what moves still plays or stops it, a text is there to
/// be read, and an arrow says nothing by itself. A drag moves the paper, as ever.
extension OpenBoard {
    /// How far beside a part a click may be, and how far beside a curve, in points.
    private static let slip: CGFloat = 3, slipOfCurve: CGFloat = 12

    /// What somebody means who clicks here, in points from the top left corner of the paper.
    func part(at place: CGPoint) -> BoardPart? {
        guard !isText, !canMove else { return nil }
        let named = laidOut.parts.filter { !$0.isLink && !$0.name.allSatisfy(\.isWhitespace) }
        let around = named.filter { $0.outline.insetBy(dx: -Self.slip, dy: -Self.slip).contains(place) }
        if let smallest = around.min(by: { $0.outline.area < $1.outline.area }) { return smallest }
        func distance(_ part: BoardPart) -> CGFloat { part.middles.map { hypot($0.x - place.x, $0.y - place.y) }.min() ?? .infinity }
        return named.min { distance($0) < distance($1) }.flatMap { distance($0) <= Self.slipOfCurve ? $0 : nil }
    }

    /// Where the part that is asked about is by now, on the paper. More may have come beside it.
    var askedPlace: CGRect? { asked.flatMap { asked in laidOut.parts.first { $0.isSame(as: asked) }?.outline } }
}

extension Drawings {
    /// Whether nobody is told about a part right now, and nothing is drawn.
    private var canAskAboutPart: Bool { !answer.isRunning && !boards.contains { $0.asked != nil } }

    /// Returns false for a click on nothing in particular.
    func askAboutPart(of id: OpenBoard.ID, at place: CGPoint) -> Bool {
        guard let board = boards.first(where: { $0.id == id }), board.seen == nil, let part = board.part(at: place) else { return false }
        if canAskAboutPart { onPartClick?(board, part) }
        return true
    }

    /// The line around the part that is told about. Nil takes it away.
    func mark(_ part: BoardPart?, on id: OpenBoard.ID? = nil) {
        guard part != nil || boards.contains(where: { $0.asked != nil }) else { return }
        boards = boards.map { $0.asking(about: $0.id == id ? part : nil) }
    }
}

extension AppState {
    func connectPartClicks() {
        drawings.onPartClick = { [weak self] in self?.askAbout($1, on: $0) }
    }

    /// Nothing that goes on is stopped by a click but the voice, whose words are all there already. No picture is taken: the board says it all.
    private func askAbout(_ part: BoardPart, on board: OpenBoard) {
        guard !isShutDown, !isActing, !isHeld, paused == nil, door.guest == nil, !instant.isAtWork, phase != .thinking, phase != .listening else { return }
        stopEverything()
        typed.answered()
        tutor.cut()
        record.begin(isSpoken: false)
        refreshSetup()
        if let problem = setupProblem(for: .typing) { return fail(problem) }
        phase = .thinking
        drawings.mark(part, on: board.id)
        run { [self] in
            try await respond(to: PartQuestion.words(for: part), on: [], marked: Traced(part, on: board), pointingAt: board, isForMore: true)
        }
    }
}

/// What Claude is asked after a click.
enum PartQuestion {
    /// It stands in the panel and in the list of questions, so it is what somebody would have said.
    static func words(for part: BoardPart) -> String {
        switch part.kind {
        case .line: "Explain this line."
        case .object: "Tell me more about \(MathRenderer.readable(part.text))."
        default: "Tell me more about \(name(part))."
        }
    }

    private static func name(_ part: BoardPart) -> String {
        let name = MathText.spoken(part.name).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return part.label == nil && part.kind == .figure ? name : "\"\(name)\""
    }

    /// In front of the question.
    /// - Parameter place: The board and the part, as Claude knows them.
    static func note(for place: String) -> String {
        """
        The person clicked on this part of a board to hear more about it: \(place). It has a line around it while you talk.
        Say in two to four short sentences what the board does not say yet: what it is or does there, and why. Use the language of the board, and nothing on \
        the screens is meant. What is on the board stays. If a drawing says it better, add one or two things to that board that belong to this part.
        """
    }
}

extension BoardPart {
    var isLink: Bool { if case .link = kind { true } else { false } }
}

/// A thin line by the same pen around one thing on the paper.
struct PartOutline: View {
    let place: CGRect

    /// In points.
    private static let room: CGFloat = 7, corner: CGFloat = 13
    /// It is there at once, and goes more softly.
    static let change = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.08)), removal: .opacity.animation(.easeOut(duration: 0.25))
    )

    var body: some View {
        let around = place.insetBy(dx: -Self.room, dy: -Self.room)
        let corner = min(Self.corner, around.height / 2, around.width / 2)
        let outline = CGPath(roundedRect: around, cornerWidth: corner, cornerHeight: corner, transform: nil)
        let line = PenStroke(around: outline, pen: Pen(weight: 2.1, wobble: 0.7, overshoot: 14, drift: 2.2), seed: "asked")
        Path(line.path).fill(CanvasTheme.markCoral.color)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
