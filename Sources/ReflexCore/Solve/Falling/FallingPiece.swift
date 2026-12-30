/// The piece that falls: its cells on the board, each with a name. It knows no game, so it can have any shape.
struct FallingPiece: Equatable, Sendable {
    let cells: [BoardCell: String]
    /// Its upper left corner, also where no cell of it is.
    let row: Int, column: Int

    init?(_ cells: [BoardCell: String]) {
        guard let row = cells.keys.map(\.row).min(), let column = cells.keys.map(\.column).min() else { return nil }
        (self.cells, self.row, self.column) = (cells, row, column)
    }

    /// How it looks wherever it is: the same cells from its corner.
    var shape: Shape { Shape(cells: moved(-row, -column)) }
    var bottom: Int { cells.keys.map(\.row).max() ?? row }
    var right: Int { cells.keys.map(\.column).max() ?? column }
    var places: Set<BoardCell> { Set(cells.keys) }

    /// One way in which a piece can be turned.
    struct Shape: Hashable, Sendable {
        let cells: [BoardCell: String]

        /// What it is made of, however it is turned.
        var parts: [String] { cells.values.sorted() }

        /// The same cells, whatever is in them.
        var plain: Shape { Shape(cells: cells.mapValues { _ in FallingPiece.full }) }

        /// A quarter further, clockwise.
        var turned: Shape {
            let last = cells.keys.map(\.row).max() ?? 0
            return Shape(cells: Dictionary(uniqueKeysWithValues: cells.map { (BoardCell(row: $0.key.column, column: last - $0.key.row), $0.value) }))
        }

        /// This one first, and then the others.
        var turns: [Shape] { [self, turned, turned.turned, turned.turned.turned] }

        func at(_ row: Int, _ column: Int) -> FallingPiece? {
            FallingPiece(Dictionary(uniqueKeysWithValues: cells.map { (BoardCell(row: $0.key.row + row, column: $0.key.column + column), $0.value) }))
        }
    }

    private func moved(_ down: Int, _ across: Int) -> [BoardCell: String] {
        Dictionary(uniqueKeysWithValues: cells.map { (BoardCell(row: $0.key.row + down, column: $0.key.column + across), $0.value) })
    }

    func by(_ down: Int, _ across: Int = 0) -> FallingPiece { FallingPiece(moved(down, across)) ?? self }

    // MARK: - As a solver has it

    /// [[r,c],…], with a name behind these where colors count.
    var facts: [[Any]] {
        cells.sorted { ($0.key.row, $0.key.column) < ($1.key.row, $1.key.column) }.map { $0.value == Self.full ? [$0.key.row, $0.key.column] : [$0.key.row, $0.key.column, $0.value] }
    }

    /// For a cell of which only counts that something is there.
    static let full = "#", empty = "."

    /// Nil if that is no piece.
    init?(facts value: Any?) {
        guard let all = value as? [Any], (1...16).contains(all.count) else { return nil }
        var cells: [BoardCell: String] = [:]
        for one in all {
            guard let parts = one as? [Any], parts.count >= 2, let row = parts[0] as? Int, let column = parts[1] as? Int, abs(row) < 60, abs(column) < 60 else { return nil }
            cells[BoardCell(row: row, column: column)] = parts.count > 2 ? parts[2] as? String ?? Self.full : Self.full
        }
        guard cells.count == all.count else { return nil }
        self.init(cells)
    }
}

/// Everything that lies still, and the room around it.
struct FallingPile: Equatable, Sendable {
    let rows: Int, columns: Int
    let cells: [BoardCell: String]

    init(rows: Int, columns: Int, cells: [BoardCell: String] = [:]) { (self.rows, self.columns, self.cells) = (rows, columns, cells) }

    init(_ board: BoardState) {
        let all = board.cells.enumerated().flatMap { row, names in names.enumerated().map { (BoardCell(row: row, column: $0.offset), $0.element) } }
        self.init(rows: board.rows, columns: board.columns, cells: Dictionary(uniqueKeysWithValues: all.filter { $0.1 != FallingPiece.empty && !$0.1.isEmpty }))
    }

    var places: Set<BoardCell> { Set(cells.keys) }
    var names: [[String]] { (0..<rows).map { row in (0..<columns).map { cells[BoardCell(row: row, column: $0)] ?? FallingPiece.empty } } }

    /// Whether nothing is in its way there. Above the board there is room.
    func hasRoom(for piece: FallingPiece) -> Bool {
        piece.cells.keys.allSatisfy { $0.row < rows && (0..<columns).contains($0.column) && cells[$0] == nil }
    }

    /// Where it comes to rest if nobody does anything.
    func landing(of piece: FallingPiece) -> FallingPiece {
        var last = piece
        while hasRoom(for: last.by(1)) { last = last.by(1) }
        return last
    }

    /// The board as the solver gets it.
    func state(_ piece: FallingPiece, next: FallingPiece.Shape?) -> BoardState? {
        BoardState(cells: names, beside: ["p": piece.facts].merging(next?.at(0, 0).map { ["next": $0.facts] } ?? [:]) { one, _ in one })
    }
}
