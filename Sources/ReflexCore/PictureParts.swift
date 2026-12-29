import LiveWatchCore

/// What hangs together in a picture: its box, and how many cells of it there are.
struct PicturePart: Equatable, Sendable {
    let box: PixelRect
    let count: Int
}

/// Yes or no for every cell of `step` by `step` pixels of an area. Of each cell only the first pixel is looked at.
struct PartMask {
    let area: PixelRect
    let step: Int
    private let columns: Int, rows: Int
    private let cells: [Bool]

    /// - Parameter read: Writes one row of cells, whose pixels are in the row `y` of the picture.
    init(_ area: PixelRect, step: Int, _ read: (_ y: Int, UnsafeMutablePointer<Bool>) -> Void) {
        let (columns, rows) = (area.width / step, area.height / step)
        (self.area, self.step, self.columns, self.rows) = (area, step, columns, rows)
        cells = [Bool](unsafeUninitializedCapacity: columns * rows) { memory, count in
            guard let start = memory.baseAddress else { return }
            for row in 0..<rows { read(area.y + row * step, start + row * columns) }
            count = columns * rows
        }
    }

    /// Runs of each row are joined with those that touch them in the row above, also across a corner.
    func parts() -> [PicturePart] {
        var runs = RunJoiner()
        cells.withUnsafeBufferPointer { cells in
            for row in 0..<rows {
                var column = 0
                let start = row * columns
                while column < columns {
                    guard cells[start + column] else { column += 1; continue }
                    let first = column
                    while column < columns, cells[start + column] { column += 1 }
                    runs.add(first..<column, row: row)
                }
                runs.endRow()
            }
        }
        return runs.parts.map { part in
            let box = PixelRect(x: area.x + part.box.x * step, y: area.y + part.box.y * step, width: part.box.width * step, height: part.box.height * step)
            return PicturePart(box: box, count: part.count)
        }
    }
}

private struct RunJoiner {
    private var parents: [Int] = [], boxes: [PixelRect] = [], counts: [Int] = []
    private var above: [(cells: Range<Int>, part: Int)] = [], row: [(cells: Range<Int>, part: Int)] = []
    /// The first run above that the next one can touch.
    private var next = 0

    mutating func add(_ cells: Range<Int>, row number: Int) {
        let part = parents.count
        parents.append(part)
        boxes.append(PixelRect(x: cells.lowerBound, y: number, width: cells.count, height: 1))
        counts.append(cells.count)
        while next < above.count, above[next].cells.upperBound < cells.lowerBound { next += 1 }
        var index = next
        while index < above.count, above[index].cells.lowerBound <= cells.upperBound {
            join(above[index].part, part)
            index += 1
        }
        row.append((cells, part))
    }

    mutating func endRow() { (above, row, next) = (row, [], 0) }

    private mutating func join(_ one: Int, _ other: Int) {
        let (one, other) = (root(of: one), root(of: other))
        guard one != other else { return }
        parents[other] = one
        boxes[one] = boxes[one].union(boxes[other])
        counts[one] += counts[other]
    }

    private mutating func root(of part: Int) -> Int {
        var part = part
        while parents[part] != part {
            parents[part] = parents[parents[part]]
            part = parents[part]
        }
        return part
    }

    var parts: [PicturePart] { parents.indices.filter { parents[$0] == $0 }.map { PicturePart(box: boxes[$0], count: counts[$0]) } }
}
