import LiveWatchCore

/// Turns the picture of a board into the names of its cells. What the things are called Claude has said once. From then on it goes by how they look, and asks the
/// recognizer about what it has never seen. It knows no game.
struct BoardReader {
    struct Cell: Equatable, Sendable {
        let look: CellLook
        /// Nil if nobody knows what that is.
        let name: String?
        let isSure: Bool
        /// From the nearest look of that name.
        var distance = 0.0
    }

    let grid: BoardGrid
    let paint: BoardPaint
    private(set) var book: LookBook
    /// Whether digits and letters stand there, and the recognizer reads them as Claude does.
    private(set) var isWritten: Bool
    private let reader: any PictureReading
    /// What the recognizer has said about a look, so that nothing is read twice.
    private var read: [(look: CellLook, text: String?)] = []

    private init(grid: BoardGrid, paint: BoardPaint, book: LookBook, isWritten: Bool, reader: any PictureReading) {
        (self.grid, self.paint, self.book, self.isWritten, self.reader) = (grid, paint, book, isWritten, reader)
    }

    // MARK: - Reading

    /// By their looks alone, which takes some milliseconds.
    /// - Parameter before: The cells of an earlier picture. What looks as it did there is not looked up again.
    /// - Parameter last: The picture that was read before this one, and what was seen in it. A cell with the same pixels need not be looked at.
    func cells(_ picture: ColorPicture, before: [Cell] = [], last: (picture: ColorPicture, cells: [Cell])? = nil) -> [Cell] {
        grid.cells.enumerated().map { index, cell in
            let box = grid.box(cell)
            var look: CellLook?
            if let last, last.cells.indices.contains(index), picture.isSame(as: last.picture, in: box) { look = last.cells[index].look }
            let seen = look ?? CellLook(picture, box)
            if before.indices.contains(index), before[index].look == seen { return before[index] }
            return self.cell(seen)
        }
    }

    private func cell(_ look: CellLook) -> Cell {
        let reading = book.reading(look), shade = paint.name(of: look)
        // Where the color is the whole name, nothing has to stand there.
        if look.ink < 6, let shade, book.entries.allSatisfy({ $0.look.ink >= 6 || $0.name.isEmpty }) { return Cell(look: look, name: shade, isSure: true) }
        return Cell(look: look, name: reading.name.map { $0 + (shade ?? "") }, isSure: reading.isSure, distance: reading.distance)
    }

    /// So far from everything known a look is read as well, where nothing else says what it has to be: a 4 is not so far from a 2.
    private static let doubtful = 0.06

    /// The same, and what nobody knows is read. Takes some 20 ms for each new look.
    /// - Parameter open: Cells of which the rules cannot say what is in them.
    func reading(_ cells: [Cell], in picture: ColorPicture, open: Set<Int> = []) -> (cells: [Cell], reader: BoardReader) {
        var (next, cells) = (self, cells)
        for index in cells.indices where cells[index].name == nil || open.contains(index) && cells[index].distance > Self.doubtful {
            let look = cells[index].look, text = next.text(of: look, in: picture, at: index)
            guard let text else { continue }
            next.book = next.book.learning(text, look)
            cells[index] = Cell(look: look, name: text + (paint.name(of: look) ?? ""), isSure: true)
        }
        return (cells, next)
    }

    private mutating func text(of look: CellLook, in picture: ColorPicture, at index: Int) -> String? {
        // A plain cell that nobody has seen before. Claude knows that Wisp calls it so.
        if look.ink < 6 {
            if paint.name(of: look) != nil { return "" }
            return book.entries.contains { $0.name == "." && $0.look.ink < 6 } ? nil : "."
        }
        guard isWritten else { return nil }
        if let known = read.first(where: { $0.look == look }) { return known.text }
        let text = reader.cells(picture, [grid.box(grid.cells[index])]).first.flatMap { $0 }.flatMap { $0.isEmpty ? nil : spelled($0) }
        read.append((look, text))
        return text
    }

    /// Small and large letters look alike in many a board, so it goes by those that are there.
    private func spelled(_ text: String) -> String {
        let letters = book.entries.map(\.name).joined().filter(\.isLetter)
        if !letters.isEmpty, letters.allSatisfy(\.isLowercase) { return text.lowercased() }
        return !letters.isEmpty && letters.allSatisfy(\.isUppercase) ? text.uppercased() : text
    }

    /// The same reader, which knows from now on that this is called so.
    func learning(_ name: String, _ look: CellLook) -> BoardReader {
        var next = self
        next.book = book.learning(paint.parts(of: name).text, look)
        return next
    }

    /// How far a cell is from being that. Without a look of that name nobody can say.
    func doubt(_ cell: Cell, is name: String) -> Double {
        if cell.name == name || name == BoardState.unknown { return 0 }
        let parts = paint.parts(of: name)
        if parts.shade != paint.name(of: cell.look) { return 1 }
        // Something new can be anything that has never been there.
        guard let distance = book.distance(cell.look, to: parts.text) else { return cell.name == nil ? 0.1 : 1 }
        // Nothing else may be nearer because there is nothing else yet: then what is far from it is something new, and not that.
        return min(1, max(0, distance - book.reading(cell.look).distance, distance - LookBook.far) / book.gap)
    }
}

// MARK: - The first reading

extension BoardReader {
    /// What Claude has read and what the picture shows do not go together.
    struct Unclear: Error, Equatable { let words: String }

    /// Learns the names from a board that Claude has read, and looks for mistakes in it. A cell that looks as others with another name do, and not as those with its own, is
    /// in doubt, and so is one that the recognizer reads otherwise. Whatever then has two of three on its side counts.
    /// - Returns: The cells as they are, and what Claude had wrong.
    static func learned(
        _ picture: ColorPicture, _ grid: BoardGrid, see: [[String]], paint: BoardPaint, reader: any PictureReading
    ) throws -> (reader: BoardReader, cells: [[String]], corrected: [String]) {
        let looks = grid.cells.map { CellLook(picture, grid.box($0)) }, named = see.flatMap { $0 }
        let check = SeeCheck(names: named.map { paint.parts(of: $0).text }, looks: looks, isPainted: !paint.isEmpty)
        let final = try check.names(grid) { reader.cells(picture, $0.map { grid.box(grid.cells[$0]) }) }
        let corrected = grid.cells.indices.filter { final.names[$0] != check.names[$0] }.map { index in
            "row \(grid.cells[index].row + 1), column \(grid.cells[index].column + 1) is \(final.names[index]), not \(check.names[index])"
        }
        if corrected.count * 4 > looks.count { throw Unclear(words: "See and the picture have little in common. Perhaps from, to or the number of rows and columns is wrong.") }
        let book = LookBook(zip(final.names, looks).map { LookBook.Entry(name: $0, look: $1) }, isPainted: !paint.isEmpty)
        let made = BoardReader(grid: grid, paint: paint, book: book, isWritten: final.isWritten, reader: reader)
        let cells = zip(final.names, looks).map { $0 + (paint.name(of: $1) ?? "") }
        return (made, stride(from: 0, to: cells.count, by: grid.columns).map { Array(cells[$0..<$0 + grid.columns]) }, corrected)
    }
}
