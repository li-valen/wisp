import CoreGraphics
import WispCanvas

/// A board shows one kind of thing. Claude sometimes puts a command under a chart, or goes on with a chart after a text. That gets a
/// board of its own beside the one at hand, or it would be there and nobody could see it.
extension Drawings {
    /// Turns to the board that can show this line, and begins one if there is none. False when that one was closed, so the line has no place.
    func findPlace(for piece: ReplyPiece) -> Bool {
        guard answer.closed == nil, answer.board.hasContent else { return true }
        if case let .draw(.focus(id)) = piece {
            if let sheet = sheetsAtHand.first(where: { $0.page?.lines.contains { $0.id == id } == true }) { turn(to: sheet) }
            return true
        }
        guard let isText = piece.isText, isText != (answer.board.page != nil) else { return true }
        let here = answer.boardID
        if let other = answer.other {
            guard let board = boards.first(where: { $0.id == other }) else { return false }
            turn(to: board)
        } else {
            begin(for: piece, titled: ContinuedText.title(after: answer.board.title, besides: sheetsAtHand.map(\.board.title)))
        }
        answer.other = here
        return true
    }

    private func begin(for piece: ReplyPiece, titled title: String) {
        switch piece {
        case .math(.text): drawOnBoard(.math(.board(kind: .text, title: title)))
        case .math(.math): drawOnBoard(.math(.board(kind: .math, title: title)))
        case .math(.matrix), .math(.vector): drawOnBoard(.math(.board(kind: .plane, title: title)))
        case .math: drawOnBoard(.math(.board(kind: .diagram, title: title)))
        case .draw(.bar), .draw(.dot), .draw(.axis): drawOnBoard(.draw(.board(kind: .chart, title: title)))
        case .draw(.col), .draw(.item): drawOnBoard(.draw(.board(kind: .compare, title: title)))
        // The text may have come first on a board that was meant to be a timeline.
        case .draw, .speech: drawOnBoard(.draw(.board(kind: answer.board.ink.kind, title: title)))
        }
    }

    // MARK: - Where the next sheet goes

    /// To the right of the sheet before, with its top as high, because that is how people read. The one before makes room for it, unless a
    /// person put it where it is or points at it. Nil when there is no such place.
    func placeBesideSheetBefore(for size: CGSize) -> CGRect? {
        guard let before = boards.first(where: { $0.id == answer.continues }) else { return nil }
        let placement = placement()
        guard let room = placement.room(around: before.frame) else { return nil }
        func place(endingAt right: CGFloat) -> CGRect { CGRect(x: right - size.width, y: before.frame.maxY - size.height, width: size.width, height: size.height) }
        let right = place(endingAt: room.maxX)
        if right.minX >= before.frame.maxX, placement.isClear(right) { return right }
        let left = CGRect(origin: CGPoint(x: room.minX, y: before.frame.minY), size: before.frame.size), beside = place(endingAt: before.frame.maxX)
        let mayMove = !before.isHandPlaced && !before.isPinned && !answer.underPointer.contains(before.id)
        // What the pointer is on may get covered. Two full sheets leave little of the screen anyway, and nobody finds a second half on the left.
        let withoutPointer = self.placement(for: before.id, at: CGPoint(x: before.frame.midX, y: before.frame.midY))
        guard mayMove, left.maxX <= beside.minX, withoutPointer.isClear(left) else { return nil }
        replace(before.at(left, byHand: false))
        return beside
    }
}

private extension BoardPlacement {
    func isClear(_ frame: CGRect) -> Bool { keepClear.allSatisfy { !$0.intersects(frame) } }
}

private extension ReplyPiece {
    /// Whether it writes, or draws something else. Nil for a line that suits any board.
    var isText: Bool? {
        switch self {
        case .math(.text): true
        case .math(.board), .speech: nil
        case .math: false
        case .draw(.node), .draw(.edge), .draw(.group), .draw(.bar), .draw(.dot), .draw(.axis), .draw(.col), .draw(.item): false
        case .draw: nil
        }
    }
}
