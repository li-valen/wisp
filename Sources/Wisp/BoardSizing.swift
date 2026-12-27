import CoreGraphics
import WispCanvas

/// How large a board is drawn. The same rules hold on the screen, on the shelf and in a file, so it looks the same everywhere.
/// Works on any thread.
enum BoardSizing {
    /// The room on a 14 inch MacBook, for when no display is known.
    static let laptop = CGSize(width: 1464, height: 831)

    /// The board laid out for a room, and the size of its paper, which never gets smaller than it was.
    static func sheet(
        of board: LiveBoard, in room: BoardRoom, from old: CGSize? = nil, isDone: Bool = true
    ) -> (laidOut: LaidOutSheet, paper: CGSize) {
        let laidOut = SheetLayout.layout(board, preferring: room.usual, upTo: room.most)
        let start = old ?? room.paper(for: board)
        let whole = isDone ? laidOut.finished() : laidOut.growing()
        let sheet = room.isGrowing ? whole.leavingRoom(on: start.width) : whole
        return (sheet, CGSize(width: max(start.width, sheet.size.width), height: max(start.height, room.height(sheet.size.height, for: board))))
    }
}
