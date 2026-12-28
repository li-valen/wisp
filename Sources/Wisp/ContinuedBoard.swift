import CoreGraphics
import WispVisuals

/// A board that somebody is reading while more is added to it.
extension OpenBoard {
    /// The board with more on it. What is there keeps its place and its size, on the paper and on the screen, so the paper only
    /// grows to the right and down.
    /// - Parameters:
    ///   - fresh: How the longer board would be laid out from nothing.
    ///   - room: What the board may cover of its screen.
    ///   - isWatched: Somebody watches while it fills, so what is new rather goes around the rest than that the rest makes room for it.
    /// - Returns: Nil when there is no room for that.
    func continued(with board: LiveVisual, as fresh: LaidOutVisual, in room: CGRect, isWatched: Bool = false) -> OpenBoard? {
        let most = BoardCard.paper(in: CGSize(width: room.maxX - frame.minX, height: frame.maxY - room.minY))
        // A board that the user moved half off the screen is still as large as it is.
        let limit = CGSize(width: max(most.width, paper.width), height: max(most.height, paper.height))
        guard let sheet = laidOut.continued(with: board, as: fresh, upTo: limit) ?? (isWatched ? laidOut.extended(with: board, upTo: limit) : nil) else { return nil }
        let height = min(self.room.height(sheet.size.height, for: board), limit.height)
        let paper = CGSize(width: max(paper.width, sheet.size.width), height: max(paper.height, height))
        let size = BoardCard.size(for: paper)
        return showing(board, sheet, paper: paper, in: CGRect(x: frame.minX, y: frame.maxY - size.height, width: size.width, height: size.height))
    }
}
