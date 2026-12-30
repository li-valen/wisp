import LiveWatchCore

// Pages like to light up what is done: a full row, a line that is gone. It passes by itself, and nothing in it can be read until then.
extension BoardPlay {
    /// So far another ground is no mark any more, all three colors together. And so long the light may last once everything is done.
    private static let lights = 120, passes = 4.0

    /// Whether the board is that one, but for some cells that have a wholly different ground than before. In a puzzle for one nothing else can have happened there, so it goes on
    /// at once, and `isProved` looks at the end. Where the ground says something, or somebody else moves, it has to be seen.
    func isOnlyLit(_ seen: [BoardReader.Cell], _ next: BoardState) -> Bool {
        guard !rules.hasOther, next.isKnown, !reader.book.groundCounts, reader.paint.isEmpty, cells.count == seen.count else { return false }
        var lit = 0, doubt = 0.0
        for (index, name) in next.cells.joined().enumerated() where seen[index].name != name || !seen[index].isSure {
            if isLit(seen[index], cells[index]) { lit += 1 } else { doubt += reader.doubt(seen[index], is: name) }
        }
        // Something over most of the board is a window that has come up.
        return lit > 1 && lit * 2 < seen.count && doubt < Self.mostDoubt
    }

    private func isLit(_ cell: BoardReader.Cell, _ before: BoardReader.Cell) -> Bool { cell.look.ground.distance(to: before.look.ground) > Self.lights }

    /// Waits until the light is gone, and looks whether everything is there.
    /// - Returns: False if something is not. `state` is what there is then.
    func isProved() throws -> Bool {
        guard isUnproved else { return true }
        let limit = reflex.now + Self.passes
        while reflex.now < limit {
            let picture = try standsStill(), seen = look(picture)
            if doubt(seen, state) < Self.mostDoubt { break }
            _ = try reflex.next(after: picture, until: min(limit, reflex.now + 0.1))
        }
        isUnproved = false
        let seen = look(reflex.newest), names = state.cells.flatMap { $0 }
        let missing = seen.indices.filter { seen[$0].name != names[$0] && seen[$0].isSure && !isLit(seen[$0], cells[$0]) }
        // Once it is solved, many a page puts a window over the board.
        guard !missing.isEmpty, missing.count * 4 < seen.count else { return true }
        let there = names.indices.map { missing.contains($0) ? seen[$0].name ?? names[$0] : names[$0] }
        guard let now = state.with(stride(from: 0, to: there.count, by: reader.grid.columns).map { Array(there[$0..<$0 + reader.grid.columns]) }) else { return true }
        state = now
        return false
    }
}
