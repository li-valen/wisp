import LiveWatchCore

/// Reads the piece that comes next from the place beside the board where it is shown.
enum FallingPreview {
    /// The least of a square that is full if a cell of the piece is there, and the most if none is, in hundredths.
    private static let fullest = 65, emptiest = 25

    /// Nil if it is none of these. Whatever turn it is shown in, the cells are as large as each other.
    static func shape(_ picture: ColorPicture, _ area: PixelRect, among shapes: Set<FallingPiece.Shape>) -> FallingPiece.Shape? {
        guard let area = area.intersection(picture.frame), area.width > 8, area.height > 8 else { return nil }
        let ground = ground(picture, area), step = max(1, min(area.width, area.height) / 60)
        var found: [(x: Int, y: Int, far: Int)] = []
        for y in stride(from: area.y, to: area.maxY, by: step) {
            for x in stride(from: area.x, to: area.maxX, by: step) { found.append((x, y, picture.color(x, y).distance(to: ground))) }
        }
        // Some draw the empty cells there as well, only paler.
        let least = max(75, (found.map(\.far).max() ?? 0) * 45 / 100), dots = found.filter { $0.far > least }.map { (x: $0.x, y: $0.y) }
        guard let left = dots.map(\.x).min(), let right = dots.map(\.x).max(), let top = dots.map(\.y).min(), let bottom = dots.map(\.y).max() else { return nil }
        let box = PixelRect(x: left, y: top, width: right - left + step, height: bottom - top + step)
        return shapes.map { (shape: $0, far: misfit($0, box, dots, step)) }.filter { $0.far != nil }.min { ($0.far ?? 1, $0.shape.cells.count) < ($1.far ?? 1, $1.shape.cells.count) }?.shape
    }

    private static func ground(_ picture: ColorPicture, _ area: PixelRect) -> PixelColor {
        let corners = [(area.x, area.y), (area.maxX - 1, area.y), (area.x, area.maxY - 1), (area.maxX - 1, area.maxY - 1)].map { picture.color($0.0, $0.1) }
        return corners.max { one, other in corners.filter { $0.distance(to: one) < 30 }.count < corners.filter { $0.distance(to: other) < 30 }.count } ?? corners[0]
    }

    /// How far the cells are from being square, or nil if it is not that shape.
    private static func misfit(_ shape: FallingPiece.Shape, _ box: PixelRect, _ dots: [(x: Int, y: Int)], _ step: Int) -> Double? {
        let rows = (shape.cells.keys.map(\.row).max() ?? 0) + 1, columns = (shape.cells.keys.map(\.column).max() ?? 0) + 1
        let (wide, high) = (Double(box.width) / Double(columns), Double(box.height) / Double(rows)), odd = abs(wide - high) / max(wide, high)
        guard wide >= 4, high >= 4, odd < 0.2 else { return nil }
        var counts: [BoardCell: Int] = [:]
        for dot in dots { counts[BoardCell(row: min(Int(Double(dot.y - box.y) / high), rows - 1), column: min(Int(Double(dot.x - box.x) / wide), columns - 1)), default: 0] += 1 }
        let most = wide * high / Double(step * step)
        for row in 0..<rows {
            for column in 0..<columns {
                let cell = BoardCell(row: row, column: column), share = Int(Double(counts[cell] ?? 0) / most * 100)
                if shape.cells[cell] != nil ? share < fullest : share > emptiest { return nil }
            }
        }
        return odd
    }
}
