/// By how many whole pixels something has moved.
struct PatchMove: Equatable, Sendable {
    static let still = PatchMove(right: 0, down: 0)

    let right: Int
    let down: Int

    /// The same area, moved.
    func applied(to area: PixelRect) -> PixelRect {
        PixelRect(x: area.x + right, y: area.y + down, width: area.width, height: area.height)
    }

    func isClose(to other: PatchMove, within pixels: Int) -> Bool {
        abs(right - other.right) <= pixels && abs(down - other.down) <= pixels
    }
}

/// A place where the thing fits.
struct PatchMatch: Sendable {
    let move: PatchMove
    /// What is left of the way, in pixels, less than one.
    fileprivate let rest: (right: Float, down: Float)
    /// Per pixel of the thing. Zero is identical.
    let difference: Float
}

/// How a thing and what is around it look in the old picture, cell by cell. All places are pixels of the new pictures.
///
/// Pictures are smaller than the display. A page that scrolls by whole pixels of the display moves by a fraction of a pixel
/// here, and then every letter looks a little different. So both pictures are blurred slightly, the fraction is worked out,
/// and what it explains does not count as a difference.
struct PatchLook: Sendable {
    /// Cells with less than this between their darkest and lightest pixel are plain.
    private static let detail: UInt8 = 16
    /// Measured with real letters at every fraction of a pixel: the same text stays below 0.1 of its contrast, and other text
    /// starts at 0.24.
    private static let tolerance: Float = 0.1
    private static let noise: Float = 3
    private static let longestRest: Float = 0.75
    private static let cellSize = 8
    /// How far around the thing it looks. Wide, because rows with the same name often differ in another column.
    private static let reach = (across: 640, down: 64)
    /// Of a large thing, about this many cells are tried at every place, and all of them only where these fit.
    private static let sampleSize = 256
    /// One cell in so many may look different. Smaller things have to fit in every cell.
    private static let cellsPerSlip = 1_000
    /// Fewer cells than this prove nothing.
    static let fewCells = 3

    struct Cell: Sendable {
        let area: PixelRect
        let contrast: UInt8
        var isDetailed: Bool { contrast >= PatchLook.detail }
    }

    /// The thing with its surroundings.
    let window: PixelRect
    let own: [Cell]
    /// Some of them, spread evenly.
    let sample: [Cell]
    /// Without the plain ones.
    let around: [Cell]
    /// The plain ones around a thing that is alone. That nothing is there is all there is to know it by.
    let empty: [Cell]
    let soft: SoftPatch

    /// Whether there is nothing around it that could tell it from others of its kind.
    var isAlone: Bool { around.count < Self.fewCells }
    /// Whether it is more than a plain area or a dot, which could be anywhere.
    var isDistinct: Bool { own.filter(\.isDetailed).count >= Self.fewCells }

    init?(of thing: PixelRect, in old: GrayImage, at corner: PatchMove) {
        // A slope needs a neighbour on each side.
        guard let inner = thing.intersection(old.bounds.padded(by: -1)) else { return nil }
        let wide = PixelRect(
            x: inner.x - Self.reach.across, y: inner.y - Self.reach.down,
            width: inner.width + 2 * Self.reach.across, height: inner.height + 2 * Self.reach.down
        )
        guard let part = old.bounds.intersection(wide), let soft = SoftPatch(old, part: part, at: corner) else { return nil }
        let place = corner.applied(to: inner)
        let columns = Self.cuts(place.x, place.maxX, within: soft.area.x + 1, soft.area.maxX - 1)
        let rows = Self.cuts(place.y, place.maxY, within: soft.area.y + 1, soft.area.maxY - 1)
        let cells = rows.flatMap { row in
            columns.map { column in
                let area = PixelRect(x: column.lowerBound, y: row.lowerBound, width: column.count, height: row.count)
                return Cell(area: area, contrast: soft.contrast(in: area))
            }
        }
        self.soft = soft
        window = soft.area
        let own = cells.filter { place.contains($0.area) }
        self.own = own
        sample = stride(from: 0, to: own.count, by: max(own.count / Self.sampleSize, 1)).map { own[$0] }
        let others = cells.filter { !place.contains($0.area) }
        around = others.filter(\.isDetailed)
        empty = around.count < Self.fewCells ? others.filter { !$0.isDetailed } : []
    }

    /// Cells of the usual size from `start` to `end` and outward to the limits. The last one before each edge may be smaller.
    private static func cuts(_ start: Int, _ end: Int, within low: Int, _ high: Int) -> [Range<Int>] {
        let before = stride(from: start, to: low, by: -cellSize).reversed().map { max($0 - cellSize, low)..<$0 }
        let inside = stride(from: start, to: end, by: cellSize).map { $0..<min($0 + cellSize, end) }
        let after = stride(from: end, to: high, by: cellSize).map { $0..<min($0 + cellSize, high) }
        return before + inside + after
    }

    // MARK: - Comparing

    /// Nil when the thing looks different there, even in only one cell, or does not lie in the picture. `cells` are its own or
    /// the sample of them.
    func match(at move: PatchMove, in new: SoftPatch, by cells: [Cell]) -> PatchMatch? {
        guard cells.allSatisfy({ new.canCompare(move.applied(to: $0.area)) }) else { return nil }
        let rest = cells.reduce(into: PatchSlopes()) { $0.add(soft.slopes($1.area, to: new, moved: move)) }.rest
        guard abs(rest.right) <= Self.longestRest, abs(rest.down) <= Self.longestRest else { return nil }
        var (total, pixels, slips) = (Float(0), 0, 0)
        for cell in cells {
            let difference = soft.difference(cell.area, to: new, moved: move, rest: rest)
            if difference > Self.limit(cell) { slips += 1 }
            guard slips <= cells.count / Self.cellsPerSlip else { return nil }
            total += difference * Float(cell.area.area)
            pixels += cell.area.area
        }
        return PatchMatch(move: move, rest: rest, difference: total / Float(pixels))
    }

    /// Whether a cell has moved along with the thing. Nil if that place is not in the picture.
    func isAlike(_ cell: Cell, at match: PatchMatch, in new: SoftPatch) -> Bool? {
        guard new.canCompare(match.move.applied(to: cell.area)) else { return nil }
        return soft.difference(cell.area, to: new, moved: match.move, rest: match.rest) <= Self.limit(cell)
    }

    /// The numbers of the cells in `around` that belong to something fixed next to what has moved, such as a sidebar, or the
    /// toolbar above: columns and rows of cells in which every one looks the same at its old place. Only whole ones, because
    /// in a list single cells often look the same just because two rows share a word.
    func fixedCells(in new: SoftPatch) -> Set<Int> {
        let moving = around.filter { cell in
            !new.canCompare(cell.area)
                || soft.difference(cell.area, to: new, moved: .still, rest: (0, 0)) > Self.limit(cell)
        }
        let (columns, rows) = (Set(moving.map(\.area.x)), Set(moving.map(\.area.y)))
        return Set(around.indices.filter { !columns.contains(around[$0].area.x) || !rows.contains(around[$0].area.y) })
    }

    private static func limit(_ cell: Cell) -> Float {
        max(noise, tolerance * Float(cell.contrast))
    }
}
