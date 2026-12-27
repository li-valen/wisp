import CoreGraphics
import WispCanvas

/// How large a board is drawn. The same rules hold on the screen, on the shelf and in a file, so it looks the same everywhere.
/// Works on any thread.
enum BoardSizing {
    /// The room on a 14 inch MacBook, for when no display is known.
    static let laptop = CGSize(width: 1464, height: 831)
    private static let largestBoard = CGSize(width: 900, height: 560)
    private static let narrowestBoard: CGFloat = 560
    /// The part of a screen's width that a board starts out with. The rest shows what the user was looking at.
    private static let share: CGFloat = 0.45

    /// The board laid out for a room, and the size of its paper, which never gets smaller than it was.
    static func sheet(
        of board: LiveBoard, in room: CGSize, from old: CGSize? = nil, isDone: Bool = true
    ) -> (laidOut: LaidOutSheet, paper: CGSize) {
        let usual = usualPaper(in: room)
        let laidOut = SheetLayout.layout(board, preferring: usual, upTo: BoardCard.paper(in: room))
        let sheet = isDone ? laidOut.finished() : laidOut.growing()
        let start = old ?? CGSize(width: usual.width, height: min(openingHeight(of: board), usual.height))
        return (sheet, CGSize(width: max(start.width, sheet.size.width), height: max(start.height, sheet.size.height)))
    }

    static func usualPaper(in room: CGSize) -> CGSize {
        let most = BoardCard.paper(in: room)
        return CGSize(
            width: min(max(room.width * share, narrowestBoard), largestBoard.width, most.width), height: min(largestBoard.height, most.height)
        )
    }

    /// Enough for a usual board of its kind, so that the sheet keeps its size while the board fills.
    private static func openingHeight(of board: LiveBoard) -> CGFloat {
        guard !board.hasMath else { return 360 }
        switch board.ink.kind {
        case .flow, .timeline: return 360
        case .tree, .compare: return 420
        case .chart: return 440
        case .cycle: return 500
        }
    }
}
