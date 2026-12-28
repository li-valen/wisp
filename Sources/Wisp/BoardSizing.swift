import CoreGraphics
import WispCanvas
import WispVisuals

/// How large a board is drawn. The same rules hold on the screen, on the shelf and in a file, so it looks the same everywhere.
/// Works on any thread.
enum BoardSizing {
    /// The room on a 14 inch MacBook, for when no display is known.
    static let laptop = CGSize(width: 1464, height: 831)

    /// The board laid out for a room, and the size of its paper, which never gets smaller than it was.
    static func sheet(
        of board: LiveVisual, in room: BoardRoom, from old: CGSize? = nil, isDone: Bool = true
    ) -> (laidOut: LaidOutVisual, paper: CGSize) {
        // A stage has one size for good, so that nothing about its card ever moves.
        if let stage = board.stage {
            let scene = StageScene(stage, in: room.most)
            return (.stage(scene), scene.size)
        }
        let laidOut = LaidOutVisual.sheet(SheetLayout.layout(board.sheet, preferring: room.usual, upTo: room.most))
        let start = old ?? room.paper(for: board)
        let whole = isDone ? laidOut.finished() : laidOut.growing()
        let sheet = room.isGrowing ? whole.leavingRoom(on: start.width) : whole
        return (sheet, CGSize(width: max(start.width, sheet.size.width), height: max(start.height, room.height(sheet.size.height, for: board))))
    }
}
