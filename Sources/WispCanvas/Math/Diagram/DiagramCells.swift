import CoreGraphics

/// The row and column of each object, counted in the tracks that the layout makes. A track may hold nothing.
struct DiagramCells {
    struct Cell: Hashable {
        let row: Int
        let col: Int

        /// Roughly to scale, since columns are further apart than rows.
        var place: CGPoint { CGPoint(x: CGFloat(col) * 1.25, y: CGFloat(row)) }
    }

    let cells: [Cell]
    let rows: Int
    let cols: Int

    /// Two objects in one cell sit side by side, the later one in the next free cell of the row. A run of rows or columns
    /// without objects counts as one, whose room is kept because something may still arrive there.
    init(_ objects: [MathBoard.Object]) {
        let free = objects.reduce(into: [Cell]()) { taken, object in
            var col = object.col
            while taken.contains(Cell(row: object.row, col: col)) { col += 1 }
            taken.append(Cell(row: object.row, col: col))
        }
        let isFromZero = free.contains { $0.row == 0 || $0.col == 0 }
        let (rowTracks, colTracks) = (Self.tracks(free.map(\.row), isFromZero), Self.tracks(free.map(\.col), isFromZero))
        cells = free.map { Cell(row: rowTracks[$0.row] ?? 0, col: colTracks[$0.col] ?? 0) }
        rows = (rowTracks.values.max() ?? -1) + 1
        cols = (colTracks.values.max() ?? -1) + 1
    }

    private static func tracks(_ numbers: [Int], _ isFromZero: Bool) -> [Int: Int] {
        let used = Set(numbers).sorted()
        guard let first = used.first else { return [:] }
        let start = [first: isFromZero && first > 0 ? 1 : 0]
        return zip(used, used.dropFirst()).reduce(into: start) { tracks, pair in
            tracks[pair.1] = (tracks[pair.0] ?? 0) + (pair.1 - pair.0 > 1 ? 2 : 1)
        }
    }
}
