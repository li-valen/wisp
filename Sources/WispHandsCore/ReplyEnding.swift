/// Half of all replies that need another look end with a wait without a number. The next picture and list can be taken meanwhile, as after any other last step,
/// and they count if nothing has changed until the wait is over. So it is not a step of its own then, but how the turn settles.
@MainActor
final class ReplyEnding {
    /// Whether the reply, as far as it was read, ends like that.
    private(set) var isWait = false
    private var lastRead: HandCommand?
    private var lastDone: HandCommand?
    /// The one behind a wait that turned out not to be the last.
    private var ahead: HandsPiece?

    func reads(_ piece: HandsPiece, counts: Bool) {
        isWait = counts && Self.isShortWait(piece, after: lastRead)
        lastRead = piece.command
    }

    /// What is to be carried out next. Nil at the end of the reply, also if only such a wait is left.
    func next(_ read: () async -> HandsPiece?) async -> HandsPiece? {
        var piece = ahead
        ahead = nil
        if piece == nil { piece = await read() }
        if let wait = piece, Self.isShortWait(wait, after: lastDone) {
            ahead = await read()
            if ahead == nil, isWait { return nil }
        }
        lastDone = piece?.command
        return piece
    }

    /// Something went wrong before it.
    func breaksOff() { isWait = false }

    /// What is opened can take long, and another app may come up meanwhile. There the wait stays a step.
    private static func isShortWait(_ piece: HandsPiece, after last: HandCommand?) -> Bool {
        guard piece.command == .wait(seconds: nil), let last else { return false }
        switch last {
        case .click, .key, .menu, .type, .drag: return true
        case .open, .focus, .scroll, .wait, .done: return false
        }
    }
}

private extension HandsPiece {
    var command: HandCommand? { if case let .step(step) = self { step.command } else { nil } }
}
