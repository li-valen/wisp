import LiveWatchCore

/// Where the cells of a board are in the picture. Claude names the middles of two of them, which are a few pixels off, and the lines or edges between the cells say it
/// more exactly.
struct BoardGrid: Equatable, Sendable {
    let rows: Int, columns: Int
    /// The left and upper edge of the first cell, and from one cell to the next, in pixels of Claude's picture.
    let left: Double, top: Double, across: Double, down: Double
    /// Seen from the far side: the first cell of the solver is the last one here.
    let isTurned: Bool

    /// Nil if that is no board that anybody could read.
    init?(from first: (x: Double, y: Double), to last: (x: Double, y: Double), rows: Int, columns: Int, isTurned: Bool = false) {
        guard rows > 0, columns > 0, rows * columns > 1 else { return nil }
        let wide = columns > 1 ? (last.x - first.x) / Double(columns - 1) : (last.y - first.y) / Double(rows - 1)
        let high = rows > 1 ? (last.y - first.y) / Double(rows - 1) : wide
        guard wide >= 12, high >= 12, wide < 600, high < 600, max(wide, high) < 3 * min(wide, high) else { return nil }
        self.init(rows: rows, columns: columns, left: first.x - wide / 2, top: first.y - high / 2, across: wide, down: high, isTurned: isTurned)
    }

    private init(rows: Int, columns: Int, left: Double, top: Double, across: Double, down: Double, isTurned: Bool) {
        (self.rows, self.columns, self.left, self.top, self.across, self.down, self.isTurned) = (rows, columns, left, top, across, down, isTurned)
    }

    var frame: PixelRect { PixelRect(x: Int(left.rounded()), y: Int(top.rounded()), width: Int((across * Double(columns)).rounded()), height: Int((down * Double(rows)).rounded())) }

    /// Of the cell as the solver counts them.
    func box(_ cell: BoardCell) -> PixelRect {
        let (row, column) = isTurned ? (rows - 1 - cell.row, columns - 1 - cell.column) : (cell.row, cell.column)
        let (x, y) = (left + Double(column) * across, top + Double(row) * down)
        return PixelRect(x: Int(x.rounded()), y: Int(y.rounded()), width: Int(across.rounded()), height: Int(down.rounded()))
    }

    var cells: [BoardCell] { (0..<rows).flatMap { row in (0..<columns).map { BoardCell(row: row, column: $0) } } }

    func contains(_ cell: BoardCell) -> Bool { (0..<rows).contains(cell.row) && (0..<columns).contains(cell.column) }

    /// The same, moved and stretched a little to where the edges are.
    func snapped(to picture: ColorPicture) -> BoardGrid {
        let around = frame.padded(by: Int(max(across, down) / 2))
        guard let area = around.intersection(picture.frame) else { return self }
        let (x, y) = (EdgeProfile(picture, area, isAcross: true), EdgeProfile(picture, area, isAcross: false))
        let one = x.fit(start: left, pitch: across, count: columns), two = y.fit(start: top, pitch: down, count: rows)
        return BoardGrid(rows: rows, columns: columns, left: one.start, top: two.start, across: one.pitch, down: two.pitch, isTurned: isTurned)
    }
}

/// How much of an edge there is at each column of pixels, or at each row.
private struct EdgeProfile {
    private let first: Int
    private let sums: [Double]

    init(_ picture: ColorPicture, _ area: PixelRect, isAcross: Bool) {
        let (length, breadth) = isAcross ? (area.width, area.height) : (area.height, area.width)
        first = isAcross ? area.x : area.y
        var sums = [Double](repeating: 0, count: length)
        for other in stride(from: 1, to: breadth, by: 3) {
            for index in 1..<max(length, 1) {
                let (x, y) = isAcross ? (area.x + index, area.y + other) : (area.x + other, area.y + index)
                let difference = PixelColor.distance(picture.pixel(x, y), picture.pixel(isAcross ? x - 1 : x, isAcross ? y : y - 1))
                // A thin line counts as much as a strong one: what counts is how far it goes.
                if difference > 14 { sums[index] += min(Double(difference), 90) }
            }
        }
        self.sums = sums
    }

    /// The best edge within a pixel of there.
    private func edge(at place: Double) -> Double {
        let index = Int(place.rounded()) - first
        return (index - 1...index + 1).reduce(0) { max($0, sums.indices.contains($1) ? sums[$1] : 0) }
    }

    func fit(start: Double, pitch: Double, count: Int) -> (start: Double, pitch: Double) {
        let whole = pitch * Double(count), reach = pitch * 0.3
        var best = (start: start, pitch: pitch, score: score(start, pitch, count) * 1.02)
        var shift = -reach
        while shift <= reach {
            var stretch = -min(whole * 0.05, pitch * 0.5)
            while stretch <= min(whole * 0.05, pitch * 0.5) {
                let next = pitch + stretch / Double(count), from = start + shift - stretch / 2
                // What Claude has said is hardly ever far off, so of two that are as good it is the nearer one.
                let score = score(from, next, count) * (1 - 0.15 * abs(shift) / reach - 0.1 * abs(stretch) / pitch)
                if score > best.score { best = (from, next, score) }
                stretch += 1
            }
            shift += 1
        }
        return exact(best.start, best.pitch, count)
    }

    /// To a part of a pixel: a straight line through the strongest edge near each place. Two pixels off, and the same piece looks different at both ends of a board.
    private func exact(_ start: Double, _ pitch: Double, _ count: Int) -> (start: Double, pitch: Double) {
        let near = max(2, Int(pitch * 0.05))
        let found = (0...count).compactMap { number -> (number: Double, place: Double, weight: Double)? in
            let middle = Int((start + Double(number) * pitch).rounded()) - first, around = (middle - near...middle + near).filter(sums.indices.contains)
            guard let best = around.max(by: { sums[$0] < sums[$1] }), sums[best] > 0 else { return nil }
            return (Double(number), Double(best + first), sums[best])
        }
        let whole = found.reduce(0) { $0 + $1.weight }
        guard found.count > 1, whole > 0 else { return (start, pitch) }
        let (x, y) = (found.reduce(0) { $0 + $1.number * $1.weight } / whole, found.reduce(0) { $0 + $1.place * $1.weight } / whole)
        let spread = found.reduce(0) { $0 + ($1.number - x) * ($1.number - x) * $1.weight }
        guard spread > 0 else { return (start, pitch) }
        let slope = found.reduce(0) { $0 + ($1.number - x) * ($1.place - y) * $1.weight } / spread
        return abs(slope - pitch) < pitch * 0.05 ? (y - slope * x, slope) : (start, pitch)
    }

    private func score(_ start: Double, _ pitch: Double, _ count: Int) -> Double {
        let edges = (0...count).map { edge(at: start + Double($0) * pitch) }
        // One strong line somewhere is no grid.
        let most = (edges.reduce(0, +) / Double(edges.count)) * 2.5
        return edges.reduce(0) { $0 + min($1, most) }
    }
}
