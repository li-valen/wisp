import LiveWatchCore
import WispHandsCore

/// Plays a game in which pieces fall while one thinks. The solver says where each may lie, and this sees the piece, steers it there and lets it drop. It knows
/// no game. For one call of `play`, on the thread of the program.
final class FallingPlay {
    /// So long nothing may move before it is over, and so long a page may take until it begins.
    static let silence = 3.0, start = 10.0
    private static let look = 0.05

    let reflex: Reflex, order: PlayOrder, keys: FallingKeys, desk: SolverDesk, rules: FallingRules, world: SolverWorld
    var grid: BoardGrid, eyes: FallingEyes?
    var pile: FallingPile, piece: FallingPiece?, ghostColor: PixelColor?
    /// Every shape that has been seen whole or is in a test, in all of its turns and whatever its colors.
    var shapes: Set<FallingPiece.Shape>
    /// The last picture and the one before in which something was elsewhere.
    var picture: ColorPicture, full: FallingEyes.Colors = [:], before: FallingEyes.Colors = [:]
    var pace = FallingPace(), turns = FallingTurns(), steering = Steering()
    /// The pile once the piece at hand lies, and for which place that was worked out.
    var expected: (place: FallingPiece, pile: FallingPile)?
    var next: FallingPiece.Shape?
    var moved: Double, fell: Double?
    /// How often one press of the drop key has only brought a piece a little farther down.
    var softly = 0
    /// How often the solver has failed in the middle of the game.
    var troubles = 0
    private(set) var pieces = 0, lines = 0, surprises = 0
    private let begin: Double

    init(_ reflex: Reflex, _ order: PlayOrder, _ keys: FallingKeys, _ desk: SolverDesk) throws {
        (self.reflex, self.order, self.keys, self.desk) = (reflex, order, keys, desk)
        let isOver = { [unowned reflex] in reflex.hasToEnd }
        world = try desk.bench.solver(order.name, isOver: isOver)
        rules = FallingRules(SolverRules(world, isOver: isOver))
        guard !rules.shapes.isEmpty else { throw SolverTrouble.odd("no test has a piece p, and each piece that can fall needs one", in: "tests") }
        shapes = Set(rules.shapes.flatMap(\.plain.turns))
        (grid, picture, pile) = (order.grid, reflex.newest, FallingPile(rows: order.grid.rows, columns: order.grid.columns))
        (begin, moved) = (reflex.now, reflex.now)
    }

    // MARK: - From the first piece to the last

    /// Returns once nothing falls any more, or once the time is up.
    func play() throws {
        do {
            try begins()
            while reflex.now < moved + max(Self.silence, pace.row * 3) {
                try takes(try reflex.next(after: picture, until: reflex.now + Self.look))
            }
        } catch let over as Over where pieces > 0 && (over.end == .timeIsUp || over.end == .refused(.limit)) { cutShort = over.end }
        countsTheLast()
        guard pieces > 0 else { throw BoardPlay.Stuck(words: "The keys have moved nothing on the board. Has the game begun, and are the keys, from and to right?") }
        if let example = world.tests.lazy.compactMap({ BoardState(json: $0) }).first { desk.bench.keep(world, example: example) }
    }

    /// The limit that ended it while the game went on.
    private var cutShort: ReflexEnd?

    /// After the last piece no other comes that would tell that it lies.
    private func countsTheLast() {
        guard steering.isDropping, let piece, let after = expected?.pile, after.places == Set(full.keys) else { return }
        (pieces, lines) = (pieces + 1, lines + rowsGone(from: pile.cells.count + piece.cells.count, to: after.cells.count))
    }

    private func rowsGone(from old: Int, to new: Int) -> Int { old > new && (old - new) % grid.columns == 0 ? (old - new) / grid.columns : 0 }

    /// Looks until there is a board with something that falls.
    private func begins() throws {
        let limit = reflex.now + Self.start
        let free = zip(grid.cells, order.see.joined()).filter { $0.1 == FallingPiece.empty }.map(\.0)
        while piece == nil {
            guard reflex.now < limit else { throw BoardPlay.Stuck(words: "Nothing falls on the board. Has the game begun, and are from and to right?") }
            // Until then each picture anew: a button or a shade may lie over the board, and it may be the one from before the game.
            let exact = order.grid.snapped(to: picture)
            guard let eyes = FallingEyes(picture, exact, paint: order.paint, free: free) else { try waits(); continue }
            (self.eyes, grid) = (eyes, exact)
            see(eyes.full(picture))
            // Nothing but one piece at the top of an empty board needs no second look.
            if let sight = FallingSight(full, [], eyes), sight.isClear, sight.piece.row < 3, shapes.contains(sight.piece.shape.plain) { appears(sight.piece, sight) } else if !findsAnew(eyes) { try waits() }
        }
        moved = reflex.now
        if let piece { try steers(piece) }
    }

    private func waits() throws { if let later = try reflex.next(after: picture, until: reflex.now + Self.look) { picture = later } }

    private func see(_ now: FallingEyes.Colors) {
        if Set(now.keys) != Set(full.keys) { before = full }
        full = now
    }

    // MARK: - One picture

    private func takes(_ later: ColorPicture?) throws {
        guard let eyes else { return }
        if let later {
            picture = later
            see(eyes.full(later))
        }
        guard let old = piece else { return }
        if let new = try landed(old, eyes) { return try comes(new, after: old) }
        if let now = falling(old, eyes) {
            follow(old, now)
            return try steers(now)
        }
        // Neither the old piece on the old pile nor a new one on the pile that was expected: a flash, or something that nobody has foreseen.
        if later != nil, Set(before.keys) != Set(full.keys), findsAnew(eyes) {
            surprises += 1
            if let piece { try steers(piece) }
        }
    }

    /// The new piece, if the old one lies where it had to and another one is there.
    private func landed(_ old: FallingPiece, _ eyes: FallingEyes) throws -> FallingSight? {
        let place = pile.landing(of: old)
        // It sticks out at the top, so there is no board after it.
        guard place.row >= 0 else { return nil }
        if expected?.place != place { expected = (place, try rules.after(place, on: pile)) }
        guard let after = expected?.pile, let sight = FallingSight(full, after.places, eyes), sight.isClear, isWhole(sight.piece) else { return nil }
        // What is about to go away with the old piece still stands there for a moment, and has the shape of a piece now and then. So has the old one on its way, if
        // nothing of it will stay.
        if sight.piece.places.isSubset(of: pile.places.union(place.places)) { return nil }
        if after.places.isSubset(of: pile.places), sight.piece.shape.parts == old.shape.parts, sight.piece.row >= old.row, falling(old, eyes) != nil { return nil }
        // Where the place of landing is drawn it is full before anything has landed.
        if let ghostColor, place.places.subtracting(old.places).contains(where: { full[$0].map { $0.distance(to: ghostColor) < 40 } ?? false && after.cells[$0] != nil }) { return nil }
        if ghostColor == nil, sight.piece.shape == old.shape, sight.piece.row >= old.row, sight.piece.column == old.column, !steering.isDropping { return nil }
        return sight
    }

    /// The same piece, wherever it is by now.
    private func falling(_ old: FallingPiece, _ eyes: FallingEyes) -> FallingPiece? {
        guard let sight = FallingSight(full, pile.places, eyes), sight.isClear else { return nil }
        ghostColor = sight.ghostColor ?? ghostColor
        if sight.piece.shape.parts == old.shape.parts { return sight.piece }
        guard sight.piece.row == 0, sight.piece.cells.count < old.cells.count else { return nil }
        // Turned at the top, a part of it is above the board.
        for up in 1...4 {
            for shape in old.shape.turns {
                if let whole = shape.at(-up, sight.piece.column), whole.places.filter({ $0.row >= 0 }) == sight.piece.places { return whole }
            }
        }
        return nil
    }

    /// Pieces often come in from above, row by row. One that no test has counts once it is all there, if it is not much larger than those: a part of the pile that
    /// lights up before it goes is no piece.
    private func isWhole(_ piece: FallingPiece) -> Bool {
        if shapes.contains(piece.shape.plain) || !order.paint.isEmpty { return shapes.contains(piece.shape.plain) }
        let sizes = shapes.map(\.cells.count)
        return piece.row > 0 && !sizes.contains(piece.cells.count) && piece.cells.count <= (sizes.max() ?? 0) + 1
    }

    private func follow(_ old: FallingPiece, _ now: FallingPiece) {
        guard now != old else { return }
        if now.shape == old.shape, now.row > old.row, !steering.isDropping {
            if let fell { pace = pace.fell(now.row - old.row, in: picture.at - fell) }
            fell = picture.at
        }
        (piece, moved) = (now, reflex.now)
    }

    /// By what has moved since the picture before. The colors of the board may have changed as well.
    private func findsAnew(_ eyes: FallingEyes) -> Bool {
        guard let found = FallingSight.moving(before, full, eyes), shapes.contains(found.piece.shape.plain) else {
            if reflex.now > moved + 0.5, reflex.now > pace.row + moved { looksAnew() }
            return false
        }
        if let piece { lines += rowsGone(from: pile.cells.count + piece.cells.count, to: found.pile.count) }
        pile = FallingPile(rows: grid.rows, columns: grid.columns, cells: found.pile.reduce(into: [:]) { cells, cell in cells[cell] = full[cell].map(eyes.name) })
        appears(found.piece, FallingSight(full, found.pile, eyes))
        return true
    }

    /// Another level often comes with other colors.
    private func looksAnew() {
        let taken = pile.places.union(expected?.place.places ?? [])
        eyes = FallingEyes(picture, grid, paint: order.paint, free: grid.cells.filter { !taken.contains($0) }) ?? eyes
    }

    private func appears(_ new: FallingPiece, _ sight: FallingSight?) {
        (piece, ghostColor, expected, steering, fell, moved) = (new, sight?.ghostColor, nil, Steering(), nil, reflex.now)
        // Of a piece with several colors the place beside the board says too little.
        next = !order.paint.isEmpty ? nil : keys.next.flatMap { FallingPreview.shape(picture, $0, among: shapes) }
    }

    private func comes(_ sight: FallingSight, after old: FallingPiece) throws {
        guard let after = expected?.pile else { return }
        lines += rowsGone(from: pile.cells.count + old.cells.count, to: after.cells.count)
        (pieces, pile) = (pieces + 1, after)
        if steering.isDropping, steering.presses == 1 { softly = 0 }
        shapes.formUnion(sight.piece.shape.plain.turns)
        appears(sight.piece, sight)
        try steers(sight.piece)
    }

    // MARK: - What came of it

    /// For the person, in the words that Claude has given for that. `#` stands for the number on the page, or for the rows that went.
    var sentence: String? {
        guard let say = order.say else { return nil }
        let read = keys.count.flatMap { area in desk.reader.numbers(reflex.newest, in: area).compactMap(\.number).first }
        return say.replacingOccurrences(of: "#", with: "\(read ?? lines)")
    }

    var words: String {
        let each = (reflex.now - begin) / Double(max(pieces, 1))
        return "\(pieces) pieces came to lie\(order.paint.isEmpty ? " and \(lines) full rows went" : ""), \((each * 100).rounded() / 100) s for each piece. " + ending
            + (surprises > 2 ? " \(surprises) times the board was not what after says." : "")
    }

    private var ending: String {
        switch cutShort {
        case .timeIsUp: "The time for one task was up, and the game goes on."
        case .some: "No more keys may be pressed in one task, and the game goes on."
        case nil: "Nothing falls any more: it is over, or it was halted."
        }
    }
}
