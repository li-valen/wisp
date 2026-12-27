import CoreGraphics
import WispCanvas

/// How large a board is drawn. The same rules hold on the screen, on the shelf and in a file, so it looks the same everywhere.
/// Works on any thread.
enum BoardSizing {
    /// The room on a 14 inch MacBook, for when no display is known.
    static let laptop = CGSize(width: 1464, height: 831)
    private typealias Layout = Drawings.Layout

    /// The board laid out for a room, and the size of its paper, which never gets smaller than it was.
    static func sheet(
        of board: LiveBoard, in room: CGSize, from old: CGSize? = nil, isDone: Bool = true
    ) -> (laidOut: LaidOutSheet, paper: CGSize) {
        let usual = usualPaper(in: room)
        let laidOut = SheetLayout.layout(board, preferring: usual, upTo: BoardCard.paper(in: room))
        let sheet = isDone ? laidOut.finished() : laidOut.growing()
        let start = old ?? CGSize(width: usual.width, height: min(Drawings.openingHeight(of: board), usual.height))
        return (sheet, CGSize(width: max(start.width, sheet.size.width), height: max(start.height, sheet.size.height)))
    }

    static func usualPaper(in room: CGSize) -> CGSize {
        let most = BoardCard.paper(in: room)
        return CGSize(
            width: min(max(room.width * Layout.share, Layout.narrowestBoard), Layout.largestBoard.width, most.width),
            height: min(Layout.largestBoard.height, most.height)
        )
    }
}
