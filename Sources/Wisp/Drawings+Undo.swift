import CoreGraphics
import WispCanvas

/// What "undo that" puts back when the last answer has changed a board: that board, as it was before.
struct Rewritten {
    let before: [OpenBoard]
    /// The sheets that a text only got with the change.
    let added: [OpenBoard.ID]
}

extension Drawings {
    /// Whether the last answer left anything on a screen or a board.
    var hasDrawnLast: Bool { lastAnswer.hasDrawn || lastAnswer.drawnID != nil }

    func hasRewritten(_ board: OpenBoard) -> Bool { that.rewritten?.before.contains { $0.id == board.id } ?? false }

    /// Call it once an answer is over, before what it changed goes to the shelf. An answer that began a board has done something new, and there is
    /// nothing that could be put back.
    func noteRewritten() {
        let changed = answer.changed.map(\.id)
        let before = (answer.before ?? []).filter { changed.contains($0.id) }
        let added = answer.changed.filter { board in !before.contains { $0.id == board.id } }
        let isOneText = added.allSatisfy { sheet in
            ContinuedText.sheets(of: sheet, among: boards).contains { other in before.contains { $0.id == other.id } }
        }
        that.rewritten = before.isEmpty || !isOneText ? nil : Rewritten(before: before, added: added.map(\.id))
    }

    /// Puts the boards back where they are now. Returns the sheets that are gone with that, or nil if there is nothing to put back any more.
    func putBack() -> [OpenBoard.ID]? {
        guard let rewritten = that.rewritten, !answer.isRunning, rewritten.before.contains(where: { old in boards.contains { $0.id == old.id } }) else { return nil }
        let restored = rewritten.before.map { old in boards.first { $0.id == old.id }.map { old.inPlace(of: $0) } ?? old }
        let staying = boards.filter { board in !rewritten.added.contains(board.id) }
        let open = staying.map { board in restored.first { $0.id == board.id } ?? board }
        boards = open + restored.filter { old in !open.contains { $0.id == old.id } }
        showStagesAgain()
        that.rewritten = nil
        that.cutOff.subtract(restored.map(\.id))
        if let first = restored.first { answer = Answer(board: first.board, boardID: first.id, drawnID: first.id, hasDrawn: true, lostLines: first.lostLines) }
        onKeep?(restored)
        return rewritten.added
    }
}

private extension OpenBoard {
    /// What the person did to the board since holds for this one as well.
    func inPlace(of now: OpenBoard) -> OpenBoard {
        let old = pinned(now.isPinned)
        guard now.isHandPlaced else { return old }
        let corner = CGPoint(x: now.frame.minX, y: now.frame.maxY - frame.height)
        return old.at(CGRect(origin: corner, size: frame.size), byHand: true)
    }
}
