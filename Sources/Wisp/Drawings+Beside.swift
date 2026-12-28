import CoreGraphics
import WispCanvas
import WispVisuals

/// A board shows one kind of thing. Claude sometimes puts a command under a chart, or goes on with a chart after a text. That gets a
/// board of its own beside the one at hand, or it would be there and nobody could see it.
extension Drawings {
    /// Turns to the board that can show this line, and begins one if there is none. False when that one was closed, so the line has no place.
    func findPlace(for piece: VisualPiece) -> Bool {
        guard answer.closed == nil, answer.board.hasContent else { return true }
        if case let .draw(.focus(id)) = piece {
            if let sheet = sheetsAtHand.first(where: { $0.page?.lines.contains { $0.id == id } == true }) { turn(to: sheet) }
            return true
        }
        guard !isAtHome(piece) else { return true }
        textEnds()
        let (here, newBoards) = (answer.boardID, answer.newBoards)
        if let other = answer.linked.other {
            if let board = boards.first(where: { $0.id == other }) { turn(to: board) } else if !turn(toComing: other) { return false }
        } else {
            begin(for: piece, titled: ContinuedText.title(after: answer.board.title, besides: sheetsAtHand.map(\.board.title)))
            answer.newBoards = newBoards  // Claude started one, and this is a part of it
        }
        answer.linked.other = here
        return true
    }

    /// The other one may still wait for its words.
    private func turn(toComing id: OpenBoard.ID) -> Bool {
        guard let coming = answer.coming.first(where: { $0.id == id }) else { return false }
        settleBoard()
        (answer.board, answer.boardID, answer.linked.continues, answer.lostLines) = (coming.board.after(answer.words), id, coming.continues, coming.lostLines)
        return true
    }

    private func isAtHome(_ piece: VisualPiece) -> Bool {
        guard answer.board.takes(piece) else { return false }
        return piece.isText.map { $0 == (answer.board.page != nil) } ?? true
    }

    private func begin(for piece: VisualPiece, titled title: String) {
        switch piece {
        case .math(.text): drawOnBoard(.math(.board(kind: .text, title: title)))
        case .math(.math): drawOnBoard(.math(.board(kind: .math, title: title)))
        case .math(.matrix), .math(.vector): drawOnBoard(.math(.board(kind: .plane, title: title)))
        case .math: drawOnBoard(.math(.board(kind: .diagram, title: title)))
        case .draw(.bar), .draw(.dot), .draw(.axis): drawOnBoard(.draw(.board(kind: .chart, title: title)))
        case .draw(.col), .draw(.item): drawOnBoard(.draw(.board(kind: .compare, title: title)))
        // The text may have come first on a board that was meant to be a timeline.
        // A thing without a board of its own: vectors beside a plane, and anything else on blank paper.
        case .stage: drawOnBoard(.stage(.board(kind: answer.board.math.kind == .plane ? .grid : .sketch, title: title, view: nil, mark: .still)))
        case .draw, .speech, .note, .unread: drawOnBoard(.draw(.board(kind: answer.board.ink.kind, title: title)))
        }
    }

    /// The board of math that this answer started, also when a remark beside it came last.
    var newMath: OpenBoard? {
        let isNew = answer.newBoards > 0 || answer.before?.contains { $0.id == answer.linked.other } != true
        let other = boards.first { $0.id == answer.linked.other && $0.board.latexKind != nil }
        return newBoard?.board.latexKind == nil && isNew ? other ?? newBoard : newBoard
    }

    // MARK: - Where the next sheet goes

    private static let gapBetweenSheets: CGFloat = 24
    /// Away from every display.
    private static let nowhere = CGPoint(x: -1_000_000, y: -1_000_000)

    /// To the right of the sheets before, with its top as high, because that is how people read. They move to the left as far as it takes,
    /// unless a person put one where it is or points at it. Nil when there is no such place.
    func placeAfterSheets(for size: CGSize) -> CGRect? {
        let sheets = sheetsBefore
        guard let last = sheets.last?.frame, let room = placement().room(around: last) else { return nil }
        let place = CGRect(x: last.maxX + Self.gapBetweenSheets, y: last.maxY - size.height, width: size.width, height: size.height)
        let shift = max(place.maxX - room.maxX, 0)
        guard shift > 0 else { return placement().isClear(place) ? place : nil }
        // What the pointer is on may get covered: two full sheets leave little of the screen anyway.
        let inTheWay = placement(for: nil, at: Self.nowhere).keepClear.filter { frame in !sheets.contains { $0.frame == frame } }
        // On whole points, or a sheet would move by a hair when it changes.
        let moved = sheets.map { $0.at($0.frame.offsetBy(dx: -shift, dy: 0).moved(inside: room), byHand: false) }
        let mayMove = sheets.allSatisfy { !$0.isHandPlaced && !$0.isPinned && !answer.underPointer.contains($0.id) }
        let isFree = moved.allSatisfy { sheet in !inTheWay.contains { $0.intersects(sheet.frame) } }
        guard mayMove, isFree, sheets[0].frame.minX - shift >= room.minX else { return nil }
        moved.forEach(replace)
        return place.offsetBy(dx: -shift, dy: 0).moved(inside: room)
    }
}

private extension BoardPlacement {
    func isClear(_ frame: CGRect) -> Bool { keepClear.allSatisfy { !$0.intersects(frame) } }
}

private extension VisualPiece {
    /// Whether it writes, or draws something else. Nil for a line that suits any board.
    var isText: Bool? {
        switch self {
        case .math(.text): true
        case .math(.board), .speech, .stage, .note, .unread: nil
        case .math: false
        case .draw(.node), .draw(.edge), .draw(.group), .draw(.bar), .draw(.dot), .draw(.axis), .draw(.col), .draw(.item): false
        case .draw: nil
        }
    }
}
