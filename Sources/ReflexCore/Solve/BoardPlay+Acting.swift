import LiveWatchCore
import WispHandsCore

// The hands of a move, and what comes of it.
extension BoardPlay {
    /// Between two clicks of one move a page may have to draw what the first has chosen.
    private static let between = 0.05, choice = 1.5

    func carryOut(_ gestures: [BoardGesture], to next: BoardState) throws {
        for gesture in gestures {
            try reflex.check()
            switch gesture {
            case let .click(cell): try click(cell)
            case let .carry(from, to): try carry(from, to: to)
            case let .key(name): try key(name)
            case let .type(text): try reflex.type(text.replacingOccurrences(of: "\\n", with: "\n"))
            case let .point(x, y):
                guard reflex.area.contains(x: x, y: y) else { throw Stuck(words: "act wants a click at \(x),\(y), outside of the window.") }
                try reflex.click([.around(x, y)])
            case let .pick(name): if try !picks(name, unless: next) { return }
            }
            reflex.acted()
        }
        // What the pointer lies on has another color on many a board.
        if gestures.contains(where: { switch $0 { case .click, .carry, .pick: true; default: false } }) { try leavesBoard() }
    }

    private func box(_ cell: BoardCell) throws -> PixelRect {
        guard reader.grid.contains(cell) else { throw SolverTrouble.odd("a cell that the board does not have", in: "act") }
        return reader.grid.box(cell)
    }

    private func click(_ cell: BoardCell) throws {
        let box = try box(cell)
        try reflex.parts.hands.click(box.midX, box.midY)
    }

    private func carry(_ from: BoardCell, to: BoardCell) throws {
        let (one, other) = (try box(from), try box(to))
        if drags { return try reflex.parts.hands.drag((one.midX, one.midY), (other.midX, other.midY)) }
        let old = reflex.newest
        try reflex.parts.hands.click(one.midX, one.midY)
        reflex.acted()
        _ = try reflex.next(after: old, until: reflex.now + Self.between)
        try reflex.parts.hands.click(other.midX, other.midY)
    }

    private func leavesBoard() throws {
        let (frame, area) = (reader.grid.frame, reflex.area), gap = 12
        let places = [(frame.x - gap, frame.y + 4), (frame.maxX + gap, frame.y + 4), (frame.x + 4, frame.y - gap), (frame.x + 4, frame.maxY + gap)]
        if let free = places.first(where: { area.contains(x: $0.0, y: $0.1) }) { try reflex.parts.hands.hover(free.0, free.1) }
    }

    private static let keys = [" ": "space", "arrowleft": "left", "arrowright": "right", "arrowup": "up", "arrowdown": "down", "return": "enter"]

    private func key(_ name: String) throws {
        guard let chord = KeyChord(parsing: Self.keys[name.lowercased()] ?? name.lowercased()), chord.modifiers.isEmpty else { throw SolverTrouble.odd("no key called \(name.prefix(12))", in: "act") }
        try reflex.parts.hands.press(chord)
    }

    /// Waits until a thing of that name comes up in a cell where it was not, and clicks it.
    /// - Returns: False if the board has gone on without it, as where a pawn always turns into a queen.
    private func picks(_ name: String, unless next: BoardState) throws -> Bool {
        let limit = reflex.now + Self.choice, before = state.cells.flatMap { $0 }, answers = rules.hasOther ? try rules.replies(next) : []
        var picture = reflex.newest
        while true {
            let seen = look(picture)
            if doubt(seen, next) < Self.mostDoubt { return false }
            if try nearest(seen, of: answers) != nil { return false }
            if let index = seen.indices.first(where: { seen[$0].name == name && before[$0] != name && seen[$0].isSure }) {
                let cell = reader.grid.cells[index], box = reader.grid.box(cell)
                // It may be the choice, or the thing itself that came without one while the other side already moves. Once it stands still that is known.
                if next.cells[cell.row][cell.column] == name, let later = try reflex.next(after: picture, until: reflex.now + Self.still) {
                    picture = later
                    continue
                }
                try reflex.parts.hands.click(box.midX, box.midY)
                return true
            }
            guard let later = try reflex.next(after: picture, until: limit) else { throw Stuck(words: "No choice with \(name) came up. Make that choice yourself.") }
            picture = later
        }
    }

    // MARK: - What comes of it

    /// How much speaks against its being that board: 0 for nothing, 1 and more for each cell that is another one.
    func doubt(_ seen: [BoardReader.Cell], _ board: BoardState) -> Double {
        var (sum, index) = (0.0, 0)
        for row in board.cells {
            for name in row {
                if seen[index].name != name { sum += reader.doubt(seen[index], is: name) }
                index += 1
                if sum > 3 { return sum }
            }
        }
        return sum
    }

    /// The same where something may lie over the board, such as an arrow or a hint: a cell that looks like nothing known counts little where the board stays as it was, and
    /// hardly more where a move has changed it, as long as another cell shows that move.
    private func doubtBelow(_ seen: [BoardReader.Cell], _ board: BoardState) -> Double {
        let (kept, moved, odd) = (0.04, 0.12, 0.15)
        var (sum, unseen, isShown, index) = (0.0, 0, false, 0)
        for (row, before) in zip(board.cells, state.cells) {
            for (name, before) in zip(row, before) {
                let cell = seen[index], isCovered = cell.name == nil || cell.distance > odd
                index += 1
                if cell.name == name { isShown = isShown || name != before && !isCovered; continue }
                if isCovered, name == before { sum += kept } else if isCovered { unseen += 1 } else { sum += reader.doubt(cell, is: name) }
                if sum > 3 { return sum }
            }
        }
        // What has never been there can be no known look.
        return unseen == 0 ? sum : isShown ? sum + Double(unseen) * moved : max(sum, doubt(seen, board))
    }

    /// Waits for the picture that shows the board after a move.
    func outcome(of next: BoardState, from before: BoardState) throws -> Outcome {
        let sent = reflex.lastAct
        var picture = reflex.newest, limit = sent + Self.answer, moved = false, changed = reflex.now
        /// Only the board has to stand still. Beside it something may move for ever.
        func follow(_ later: ColorPicture) {
            if LookFinder.hasChanged(later, picture, in: reader.grid.frame) { (limit, changed) = (min(max(limit, reflex.now + 0.4), sent + Self.longestAnswer), reflex.now) }
            picture = later
        }
        while true {
            let seen = look(picture), isNew = picture.at > sent - Reflex.play
            // Nothing in it is new, so it need not stand still.
            if isNew, next.isKnown, seen.allSatisfy(\.isSure), doubt(seen, next) == 0 { return took(seen, as: next) }
            if isNew, isOnlyLit(seen, next) {
                isUnproved = true
                return .became(next)
            }
            if doubt(seen, before) >= Self.mostDoubt || !next.isKnown && seen.map(\.look) != cells.map(\.look) { moved = true }
            if reflex.now < changed + Self.still, let later = try reflex.next(after: picture, until: min(limit, changed + Self.still)) {
                follow(later)
            } else if moved, let outcome = try settled(picture, next, before, isLast: reflex.now >= limit) {
                return outcome
            } else if reflex.now >= limit {
                return try settled(picture, next, before, isLast: true) ?? .nothing
            } else if let later = try reflex.next(after: picture, until: min(limit, reflex.now + Self.still)) {
                follow(later)
            }
        }
    }

    /// The board stands still. Nil if that is still the old one, or nothing that can stay.
    private func settled(_ picture: ColorPicture, _ next: BoardState, _ before: BoardState, isLast: Bool) throws -> Outcome? {
        let quick = look(picture)
        if next.isKnown, (rules.hasOther ? doubtBelow(quick, next) : doubt(quick, next)) < Self.mostDoubt { return took(quick, as: next) }
        if rules.hasOther, let answered = try nearest(quick, of: try rules.replies(next)) {
            _ = took(quick, as: answered)
            return .wentOn(answered)
        }
        // Also if the rules would allow that: a move that changes nothing is none.
        if doubt(quick, before) < Self.mostDoubt { return nil }
        // Something that nobody could know before, or in another color than ever: it is read.
        let seen = known(picture, next)
        if let bad = seen.firstIndex(where: { $0.name == nil }) {
            guard isLast else { return nil }
            throw unknown(bad)
        }
        let rows = Self.rows(seen, reader.grid)
        guard next.allows(rows) else { return isLast ? try surprised(by: rows, insteadOf: next) : nil }
        cells = seen
        return next.with(rows).map(Outcome.became)
    }

    /// It is this board, so what looks new in it is what the board says.
    private func took(_ seen: [BoardReader.Cell], as board: BoardState) -> Outcome {
        let names = board.cells.flatMap { $0 }
        // What lies over a cell in which nothing has changed is no look of that thing.
        for (cell, name) in zip(seen, names) where (cell.name != name || !cell.isSure) && !(rules.hasOther && book(knows: name)) {
            reader = reader.learning(name, cell.look)
        }
        cells = zip(seen, names).map { BoardReader.Cell(look: $0.look, name: $1, isSure: true) }
        return .became(board)
    }

    private func book(knows name: String) -> Bool { reader.book.entries.contains { $0.name == name } }

    /// The one of these boards that this is, if it is one and no other comes near.
    private func nearest(_ seen: [BoardReader.Cell], of boards: [BoardState]) throws -> BoardState? {
        let all = boards.map { (board: $0, doubt: doubtBelow(seen, $0)) }.sorted { $0.doubt < $1.doubt }
        guard let first = all.first, first.doubt < Self.mostDoubt else { return nil }
        // Two that look the same, as a pawn that turns into this or that, cannot be told apart by waiting.
        guard let second = all.dropFirst().first(where: { $0.board.cells != first.board.cells }) else { return first.board }
        return second.doubt - first.doubt > 0.12 ? first.board : nil
    }

    // MARK: - Somebody else

    /// So long a board may stand still in a way that no move leads to, and so long nothing may happen at all.
    private static let unclear = 3.0, silence = 120.0

    /// Waits until the other side has moved.
    /// - Returns: False if it cannot.
    func waitsForOther() throws -> Bool {
        let boards = try rules.replies(state)
        guard !boards.isEmpty else { return false }
        var picture = reflex.newest, changed = reflex.now
        let begin = reflex.now
        while true {
            let seen = look(picture)
            if doubt(seen, state) < Self.mostDoubt {
                guard let later = try reflex.next(after: picture, until: begin + Self.silence) else { throw Over(end: .quiet) }
                if LookFinder.hasChanged(later, picture, in: reader.grid.frame) { changed = reflex.now }
                picture = later
                continue
            }
            // Only the board has to stand still. Beside it something may move for ever.
            if reflex.now < changed + Self.still, let later = try reflex.next(after: picture, until: changed + Self.still) {
                if LookFinder.hasChanged(later, picture, in: reader.grid.frame) { changed = reflex.now }
                picture = later
            } else if let next = try nearest(seen, of: boards) {
                _ = took(seen, as: next)
                state = next
                return true
            } else if reflex.now > changed + Self.unclear {
                throw Stuck(words: "The other side has made something of \(state.text) that is no move by the rules: it reads \(BoardState.text(Self.rows(known(picture), reader.grid))). Look at it, and play on from there.")
            } else if let later = try reflex.next(after: picture, until: reflex.now + Self.still) {
                if LookFinder.hasChanged(later, picture, in: reader.grid.frame) { changed = reflex.now }
                picture = later
            }
        }
    }
}
