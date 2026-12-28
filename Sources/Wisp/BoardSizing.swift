import CoreGraphics
import WispCanvas
import WispVisuals

/// How large a board is drawn. The same rules hold on the screen, on the shelf and in a file, so it looks the same everywhere.
/// Works on any thread.
enum BoardSizing {
    /// The room on a 14 inch MacBook, for when no display is known.
    static let laptop = CGSize(width: 1464, height: 831)

    /// The board laid out for a room, and the size of its paper, which never gets smaller than it was.
    /// - Parameters:
    ///   - isDone: Without the lines that are only guessed while it fills.
    ///   - isWhole: All of it is here, so the paper opens around that. Otherwise it leaves some room.
    static func sheet(
        of board: LiveVisual, in room: BoardRoom, from old: CGSize? = nil, isDone: Bool = true, isWhole: Bool = true
    ) -> (laidOut: LaidOutVisual, paper: CGSize) {
        // A stage has one size for good, so that nothing about its card ever moves.
        if let stage = board.stage {
            let scene = StageScene(stage, in: room.most)
            return (.stage(scene), scene.size)
        }
        let laidOut = LaidOutVisual.sheet(SheetLayout.layout(board.sheet, preferring: room.usual, upTo: room.most))
        let start = old ?? (isWhole && !room.isGrowing ? room.least(for: board) : room.paper(for: board))
        let whole = isDone ? laidOut.finished() : laidOut.growing()
        let sheet = room.isGrowing ? whole.leavingRoom(on: start.width) : whole
        // A short text that is all here has its own height. Every other one has steps to grow by.
        let hasOwnHeight = isWhole && old == nil && (board.page == nil || !room.isGrowing && sheet.size.height <= room.paper(for: board).height)
        let height = hasOwnHeight || sheet.size.height <= start.height ? sheet.size.height : room.height(sheet.size.height, for: board)
        return (sheet, CGSize(width: max(start.width, sheet.size.width), height: max(start.height, height)))
    }
}
