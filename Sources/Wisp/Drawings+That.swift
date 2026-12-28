import AppKit
import WispCanvas
import WispVisuals

/// What "that" can be about once an answer is over: what was brought back, what was changed, and what is not whole.
struct WhatIsMeant {
    /// The board that the person had brought back last, since the last answer.
    var broughtBack: OpenBoard.ID?
    /// What "undo that" puts back.
    var rewritten: Rewritten?
    /// The boards whose answer was stopped in the middle, so there is less on them than Claude meant to write.
    var cutOff: Set<OpenBoard.ID> = []
    /// See AppState+Recalled.swift.
    var closed: ClosedText?

    /// Something of the next answer is here.
    var afterNextAnswer: WhatIsMeant { WhatIsMeant(cutOff: cutOff, closed: closed) }
}

/// A text from before Wisp was started again. It opens with the first line that belongs on it.
struct ClosedText {
    let title: String
    let open: () -> OpenBoard?
}

extension Drawings {
    var lastAnswer: Answer { earlier ?? answer }

    // MARK: - The board that is meant

    /// No picture shows the panel, so the pointer on it is on nothing.
    var isPointerOnPanel: Bool { panelFrame().map { NSMouseInRect(pointer(), $0, false) } ?? false }

    /// A board that lies under the panel is not what they point at.
    var boardAtPointer: OpenBoard? { isPointerOnPanel ? nil : boards.last { $0.frame.contains(pointer()) } }

    /// The board of text that the last answer wrote on, while it is open.
    var newText: OpenBoard? { text(of: answer) }
    /// The same for the person's last answer, also while a guest is answered.
    var ownText: OpenBoard? { text(of: aside?.answer ?? answer) }

    private func text(of answer: Answer) -> OpenBoard? { boards.last { ($0.id == answer.drawnID || $0.id == answer.linked.other) && $0.isText } }

    /// The board that was brought back since then, as long as it is open.
    var broughtBack: OpenBoard? { that.broughtBack.flatMap { id in boards.first { $0.id == id } } }

    /// The text that was shown last. If something else was, no older text is meant.
    var shownText: OpenBoard? { broughtBack.map { $0.isText ? $0 : nil } ?? newText }

    // MARK: - A text that is not whole

    var isWritingText: Bool { answer.isRunning && newText != nil }

    /// Call it when an answer is over, before what it changed goes to the shelf.
    /// - Parameter isWhole: Whether all of it came.
    func noteEnd(isWhole: Bool) {
        guard answer.isRunning else { return }
        if isWhole { return that.cutOff.subtract(answer.changed.map(\.id)) }
        if !answer.hasGoneOn, let last = answer.drawnID, answer.changed.contains(where: { $0.id == last && $0.isText }) { that.cutOff.insert(last) }
    }

    // MARK: - A text that is closed

    /// Opens the text from before the start for a line that changes it, and goes on there. A new text leaves it closed.
    func openClosedText(for command: MathCommand) {
        guard let text = that.closed, answer.isDrawing else { return }
        let isMeant = switch command {
        case .text: answer.boardID == nil && answer.board == LiveVisual()
        case let .board(kind, title): kind == .text && title == text.title
        default: false
        }
        guard isMeant else { return }
        that.closed = nil
        guard let board = text.open() else { return }
        if case .text = command { turn(to: board) }
    }
}
