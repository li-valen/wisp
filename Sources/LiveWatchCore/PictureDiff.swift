import Darwin

/// Finds what differs between two pictures: tile by tile first, then a tight box around each group of tiles that touch.
public struct PictureDiff: PictureComparing {
    /// Joining areas takes the longer the more there are. Above this, coarser tiles do the first part of it.
    private static let mostGroups = WatchLimits.areas * 4
    /// Up to here the same screen just came out a little lighter or darker.
    private static let usualNoise: UInt8 = 6

    private let noise: UInt8

    public init() { self.init(noise: Self.usualNoise) }

    init(noise: UInt8) { self.noise = noise }

    public func areas(from old: GrayImage, to new: GrayImage) -> [PixelRect] {
        guard old.bounds == new.bounds else { return [new.bounds] }
        guard var tiles = DiffTiles(from: old, to: new, noise: noise) else { return [] }
        var groups = tiles.groups
        while groups.count > Self.mostGroups {
            tiles = tiles.halved
            groups = tiles.groups
        }
        return ChangeAreas.joined(groups)
    }
}

/// For each tile of the picture the tight box around what is new in it.
private struct DiffTiles {
    private let columns: Int
    private let rows: Int
    private let boxes: [PixelRect?]

    private init(columns: Int, rows: Int, boxes: [PixelRect?]) {
        self.columns = columns
        self.rows = rows
        self.boxes = boxes
    }

    /// Nil when nothing is new. The pictures have to be of the same size.
    init?(from old: GrayImage, to new: GrayImage, noise: UInt8) {
        let (side, picture) = (PicturePair.side, new.bounds)
        let rows = (picture.height + side - 1) / side
        let boxes = PicturePair.read(old, new, noise: noise) { pair in
            (0..<rows).flatMap { row in
                pair.boxes(fromRow: row * side, height: min(side, picture.height - row * side))
            }
        }
        guard let boxes, boxes.contains(where: { $0 != nil }) else { return nil }
        self.init(columns: boxes.count / rows, rows: rows, boxes: boxes)
    }

    /// One box around each group of tiles that touch, corners included.
    var groups: [PixelRect] {
        var left = boxes
        return left.indices.compactMap { group(around: $0, takenFrom: &left) }
    }

    /// The same with tiles twice as wide and high, so that more of them touch.
    var halved: DiffTiles {
        let (across, down) = ((columns + 1) / 2, (rows + 1) / 2)
        let joined = boxes.indices.reduce(into: [PixelRect?](repeating: nil, count: across * down)) { joined, tile in
            guard let box = boxes[tile] else { return }
            let place = tile / columns / 2 * across + tile % columns / 2
            joined[place] = joined[place]?.union(box) ?? box
        }
        return DiffTiles(columns: across, rows: down, boxes: joined)
    }

    /// Nil when nothing is new in that tile, or it was in an earlier group.
    private func group(around start: Int, takenFrom left: inout [PixelRect?]) -> PixelRect? {
        guard var box = left[start] else { return nil }
        left[start] = nil
        var next = [start]
        while let tile = next.popLast() {
            let (column, row) = (tile % columns, tile / columns)
            for y in max(row - 1, 0)...min(row + 1, rows - 1) {
                for neighbor in (y * columns + max(column - 1, 0))...(y * columns + min(column + 1, columns - 1)) {
                    guard let other = left[neighbor] else { continue }
                    left[neighbor] = nil
                    box = box.union(other)
                    next.append(neighbor)
                }
            }
        }
        return box
    }
}

/// Two pictures of the same size, while their bytes are being read.
private struct PicturePair {
    private typealias Row = SIMD16<UInt8>
    /// Of a tile, in pixels: as many as are compared at once, and about as many as a letter has.
    static let side = 16

    private let old: UnsafeRawPointer
    private let new: UnsafeRawPointer
    private let width: Int
    /// A difference up to here is none.
    private let noise: Row

    static func read<Result>(
        _ old: GrayImage, _ new: GrayImage, noise: UInt8, _ body: (PicturePair) -> Result
    ) -> Result? {
        old.bytes.withUnsafeBytes { oldBytes in
            new.bytes.withUnsafeBytes { newBytes in
                guard let oldStart = oldBytes.baseAddress, let newStart = newBytes.baseAddress else { return nil }
                return body(PicturePair(old: oldStart, new: newStart, width: new.width, noise: Row(repeating: noise)))
            }
        }
    }

    /// One for each tile from left to right, nil where nothing is new.
    func boxes(fromRow top: Int, height: Int) -> [PixelRect?] {
        let lefts = stride(from: 0, to: width, by: Self.side)
        guard memcmp(old + top * width, new + top * width, height * width) != 0 else { return lefts.map { _ in nil } }
        return lefts.map { box(in: PixelRect(x: $0, y: top, width: min(Self.side, width - $0), height: height)) }
    }

    private func box(in tile: PixelRect) -> PixelRect? {
        var isNew = Row.zero  // anything but zero for a column in which something is new
        var (top, bottom) = (Int.max, 0)
        for y in tile.y..<tile.maxY {
            let start = y * width + tile.x
            let before = Self.row(at: old + start, count: tile.width)
            let after = Self.row(at: new + start, count: tile.width)
            let difference = pointwiseMax(before, after) &- pointwiseMin(before, after)
            let louder = pointwiseMax(difference, noise) &- noise
            guard Self.isAnyNew(louder) else { continue }
            isNew |= louder
            (top, bottom) = (min(top, y), y)
        }
        guard top <= bottom, let left = isNew.indices.first(where: { isNew[$0] != 0 }),
              let right = isNew.indices.last(where: { isNew[$0] != 0 }) else { return nil }
        return PixelRect(x: tile.x + left, y: top, width: right - left + 1, height: bottom - top + 1)
    }

    /// Looks at all sixteen in one go, because this runs a hundred thousand times for a whole screen.
    private static func isAnyNew(_ row: Row) -> Bool {
        let halves = unsafeBitCast(row, to: SIMD2<UInt64>.self)
        return halves.x | halves.y != 0
    }

    /// Zeros take the place of pixels past the picture's right edge.
    private static func row(at start: UnsafeRawPointer, count: Int) -> Row {
        guard count < side else { return start.loadUnaligned(as: Row.self) }
        return (0..<count).reduce(into: Row.zero) { $0[$1] = start.load(fromByteOffset: $1, as: UInt8.self) }
    }
}
