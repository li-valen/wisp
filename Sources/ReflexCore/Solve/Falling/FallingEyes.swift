import LiveWatchCore

/// Which cells are full, by nothing but their colors: whatever is not the empty board. It takes less than a millisecond, so every picture is looked at.
struct FallingEyes {
    typealias Colors = [BoardCell: PixelColor]
    /// So far from the empty board a color has to be, all three parts together.
    private static let stands = 42
    /// Two empty cells beside each other in color, as in a ground that gets darker.
    private static let near = 36

    let grid: BoardGrid, paint: BoardPaint
    /// The colors that an empty cell can have.
    let ground: [PixelColor]

    /// - Parameter free: Cells that are empty, most of them at least: a piece may have come there since.
    /// Nil if they have hardly anything in common, as while something lies over the board.
    init?(_ picture: ColorPicture, _ grid: BoardGrid, paint: BoardPaint, free: [BoardCell]) {
        let colors = free.map { Self.color(picture, grid.box($0)) }
        var groups: [[PixelColor]] = []
        for color in colors {
            if let index = groups.firstIndex(where: { $0.contains { $0.distance(to: color) <= Self.near } }) { groups[index].append(color) } else { groups.append([color]) }
        }
        // A few cells of one color are a piece, a large part of them is the board.
        let large = groups.filter { $0.count * 100 >= max(free.count, 1) * 12 && $0.count > 4 }
        guard large.reduce(0, { $0 + $1.count }) * 10 >= free.count * 6, !large.isEmpty else { return nil }
        (self.grid, self.paint, ground) = (grid, paint, large.map(Self.few).flatMap { $0 })
    }

    /// Only those that differ, so that there is little to compare with.
    private static func few(_ colors: [PixelColor]) -> [PixelColor] {
        colors.reduce(into: []) { few, color in if !few.contains(where: { $0.distance(to: color) < 9 }) { few.append(color) } }
    }

    /// The colors of all cells that are not empty.
    func full(_ picture: ColorPicture) -> Colors {
        var all: Colors = [:]
        for cell in grid.cells {
            let color = Self.color(picture, grid.box(cell))
            if !isEmpty(color) { all[cell] = color }
        }
        return all
    }

    func isEmpty(_ color: PixelColor) -> Bool { ground.contains { $0.distance(to: color) <= Self.stands } }

    /// What a cell is called: the color that Claude has named, or only that it is full.
    func name(_ color: PixelColor) -> String { paint.name(of: color) ?? FallingPiece.full }

    /// The mean of its middle. An outline, as many draw the place where a piece will land, does not reach there.
    static func color(_ picture: ColorPicture, _ box: PixelRect) -> PixelColor {
        let rim = min(box.width, box.height) / 5
        guard let area = box.padded(by: -rim).intersection(picture.frame) else { return PixelColor(red: 0, green: 0, blue: 0) }
        let step = max(1, min(area.width, area.height) / 8)
        var sum = (0, 0, 0), count = 0
        for y in Swift.stride(from: area.y, to: area.maxY, by: step) {
            for x in Swift.stride(from: area.x, to: area.maxX, by: step) {
                let pixel = picture.pixel(x, y)
                sum = (sum.0 + Int(pixel[2]), sum.1 + Int(pixel[1]), sum.2 + Int(pixel[0]))
                count += 1
            }
        }
        return PixelColor(red: sum.0 / max(count, 1), green: sum.1 / max(count, 1), blue: sum.2 / max(count, 1))
    }
}

/// What a picture shows apart from the pile that is known.
struct FallingSight {
    /// Two cells of a piece differ by less, all three parts together.
    private static let sameColor = 80

    let piece: FallingPiece
    /// Where it will land, if the page draws that.
    let ghost: Set<BoardCell>
    let ghostColor: PixelColor?
    /// Full cells that are neither the pile nor the piece nor its ghost.
    let others: Set<BoardCell>
    /// Cells of the pile that look empty.
    let missing: Set<BoardCell>

    var isClear: Bool { others.isEmpty && missing.isEmpty }

    /// Nil if there is nothing but the pile. The piece is what lies on top of all that is new, with everything that has its color.
    init?(_ full: FallingEyes.Colors, _ pile: Set<BoardCell>, _ eyes: FallingEyes) {
        let new = full.filter { !pile.contains($0.key) }
        guard let top = new.min(by: { ($0.key.row, $0.key.column) < ($1.key.row, $1.key.column) }) else { return nil }
        let own = Self.piece(from: top, in: new, eyes)
        guard let piece = FallingPiece(own.reduce(into: [:]) { $0[$1.key] = eyes.name($1.value) }) else { return nil }
        let rest = new.filter { own[$0.key] == nil }, ghost = Self.ghost(of: piece, in: rest)
        (self.piece, self.ghost, others) = (piece, ghost, Set(rest.keys).subtracting(ghost))
        (ghostColor, missing) = (ghost.first.flatMap { full[$0] }, pile.filter { full[$0] == nil })
    }

    /// Where colors have names a piece can have several.
    private static func piece(from top: (key: BoardCell, value: PixelColor), in new: FallingEyes.Colors, _ eyes: FallingEyes) -> FallingEyes.Colors {
        let own = eyes.paint.isEmpty ? new.filter { $0.value.distance(to: top.value) <= sameColor } : new.filter { eyes.paint.name(of: $0.value) != nil }
        // Only what hangs together: the same color may lie elsewhere.
        var (found, edge) = (Set([top.key]), [top.key])
        while let cell = edge.popLast() {
            for near in cell.around where own[near] != nil && found.insert(near).inserted { edge.append(near) }
        }
        return new.filter { found.contains($0.key) }
    }

    /// All of the rest that is the piece once more, farther down.
    private static func ghost(of piece: FallingPiece, in rest: FallingEyes.Colors) -> Set<BoardCell> {
        guard let low = rest.keys.map(\.row).max(), low > piece.bottom else { return [] }
        let down = piece.by(low - piece.bottom).places, places = Set(rest.keys).intersection(down)
        return places == down.subtracting(piece.places) ? places : []
    }

    // MARK: - Without a known pile

    /// Tells what falls from what lies by two pictures: it is a piece of one color that was higher up before, and nothing else has moved but its ghost.
    static func moving(_ before: FallingEyes.Colors, _ now: FallingEyes.Colors, _ eyes: FallingEyes) -> (piece: FallingPiece, pile: Set<BoardCell>)? {
        for cell in now.keys.sorted(by: { ($0.row, $0.column) < ($1.row, $1.column) }) where before[cell] == nil || before[BoardCell(row: cell.row - 1, column: cell.column)] != nil {
            guard let color = now[cell], case let own = piece(from: (cell, color), in: now, eyes), let piece = FallingPiece(own.reduce(into: [:]) { $0[$1.key] = eyes.name($1.value) }) else { continue }
            for down in 1...3 {
                let old = piece.by(-down).places
                guard old.allSatisfy({ before[$0].map { $0.distance(to: color) <= sameColor || !eyes.paint.isEmpty } ?? false }) else { continue }
                let (was, rest) = (Set(before.keys).subtracting(old), Set(now.keys).subtracting(piece.places))
                guard was.subtracting(piece.places) == rest.subtracting(old) else { continue }
                return (piece, rest.subtracting(ghost(of: piece, in: now.filter { rest.contains($0.key) && $0.value.distance(to: color) > sameColor / 2 }, on: rest)))
            }
        }
        return nil
    }

    /// The same shape in one other color, right where the piece would come to rest.
    private static func ghost(of piece: FallingPiece, in rest: FallingEyes.Colors, on pile: Set<BoardCell>) -> Set<BoardCell> {
        guard let low = rest.keys.map(\.row).max(), low > piece.bottom else { return [] }
        for down in 1...(low - piece.bottom) {
            let places = piece.by(down).places.subtracting(piece.places)
            guard let one = places.first.flatMap({ rest[$0] }), places.allSatisfy({ rest[$0].map { $0.distance(to: one) <= sameColor / 2 } ?? false }) else { continue }
            let below = piece.by(down + 1).places.subtracting(piece.by(down).places)
            if below.contains(where: { pile.contains($0) }) || piece.bottom + down == rest.keys.map(\.row).max() { return places }
        }
        return []
    }
}

extension BoardCell {
    var around: [BoardCell] { [BoardCell(row: row - 1, column: column), BoardCell(row: row + 1, column: column), BoardCell(row: row, column: column - 1), BoardCell(row: row, column: column + 1)] }
}

extension BoardPaint {
    func name(of color: PixelColor) -> String? {
        shades.map { (name: $0.key, far: Self.distance(color, $0.value)) }.min { ($0.far, $0.name) < ($1.far, $1.name) }.flatMap { $0.far < Self.far ? $0.name : nil }
    }
}
