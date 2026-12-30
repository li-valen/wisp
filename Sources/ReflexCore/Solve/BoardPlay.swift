import Foundation
import LiveWatchCore
import WispHandsCore

/// Plays by a solver: reads the board, has the next move worked out, makes it, and goes on once the picture shows what the rules say comes of it. It knows no game.
/// For one call of `play`, on the thread of the program.
final class BoardPlay {
    /// Something in the picture is not as it has to be, in words for Claude.
    struct Stuck: Error, Equatable { let words: String }

    /// A board counts as standing still when nothing in it has moved for so long.
    static let still = 0.07
    /// Within this the picture has to show a move, unless something still moves.
    static let answer = 1.2, longestAnswer = 6.0
    /// The doubt about all cells together with which a board is still taken for another one.
    static let mostDoubt = 0.3
    private static let mostSurprises = 3, engineTime = 0.5

    let reflex: Reflex, order: PlayOrder, desk: SolverDesk
    private(set) var rules: SolverRules, source: MoveSource
    var reader: BoardReader
    var cells: [BoardReader.Cell] = []
    /// The picture that was looked at last, whatever was in it.
    private var last: (picture: ColorPicture, cells: [BoardReader.Cell])?
    var state: BoardState
    /// Whether the board wants pieces dragged. Two clicks are tried first.
    var drags = false
    private(set) var moves = 0
    private var surprises = 0
    /// Whether some moves were made while a light hid what came of them.
    var isUnproved = false
    /// What Claude had read wrong.
    let corrected: [String]

    init(_ reflex: Reflex, _ order: PlayOrder, _ desk: SolverDesk) throws {
        (self.reflex, self.order, self.desk) = (reflex, order, desk)
        guard reflex.area.contains(order.grid.frame.padded(by: -Int(min(order.grid.across, order.grid.down) / 2))) else { throw Stuck(words: "The board has to be in the window with all of its cells.") }
        let grid = order.grid.snapped(to: reflex.given)
        let learned = try BoardReader.learned(reflex.given, grid, see: order.see, paint: order.paint, reader: desk.reader)
        (reader, corrected) = (learned.reader, learned.corrected)
        guard let seen = BoardState(cells: learned.cells, beside: order.have) else { throw Stuck(words: "See is no board.") }
        state = seen
        let isOver = { [unowned reflex] in reflex.hasToEnd }
        let world = try desk.bench.solver(order.name, isOver: isOver)
        rules = SolverRules(world, isOver: isOver)
        source = MoveSource(rules, desk.engines, level: order.level)
        // What they have done since is a move that is still to be found.
        if order.letsThemBegin { cells = reader.cells(reflex.given) } else { try readsAnew() }
    }

    /// The board may have gone on since Claude saw it.
    private func readsAnew() throws {
        let picture = try standsStill(), found = known(picture)
        if let bad = found.firstIndex(where: { $0.name == nil }) { throw unknown(bad) }
        cells = found
        guard let now = state.with(Self.rows(found, reader.grid)) else { throw Stuck(words: "See is no board.") }
        state = now
    }

    func close() { source.end() }

    // MARK: - Playing

    /// - Returns: Whether it is solved or over by the rules.
    func play() throws -> Bool {
        let first = state
        if order.letsThemBegin, try !waitsForOther() { return true }
        var plan: [SolverCheck.Step] = []
        while true {
            if try rules.won(state) {
                if try isProved() { break }
                plan = []
            }
            try reflex.check()
            if plan.isEmpty { plan = try nextSteps() }
            let step = plan.removeFirst()
            let made = try make(step)
            moves += 1
            if made == .other { plan = [] } else if rules.hasOther, try !rules.won(state), try !waitsForOther() { break }
            if moves == (rules.hasOther ? 3 : 6) { desk.bench.keep(rules.world, example: first) }
        }
        if moves > 0 { desk.bench.keep(rules.world, example: first) }
        return true
    }

    /// Everything until the end of a puzzle, or the next move of a game.
    private func nextSteps() throws -> [SolverCheck.Step] {
        guard rules.hasOther || rules.world.engine != nil else { return try plan() }
        guard let move = try source.moves(for: state, within: thinkingTime()).first else { throw SolverTrouble.noMove(state.text) }
        guard let next = try rules.after(state, move) else { throw SolverTrouble.breaksRules(move: move.text, number: 1, from: state.text) }
        return [SolverCheck.Step(move: move, next: next)]
    }

    /// Where chance has a part, a board without any `*` says that nothing comes by chance, and each picture would seem to be wrong.
    private func plan() throws -> [SolverCheck.Step] {
        let steps = try SolverCheck(rules: rules).plan(from: state)
        guard order.against?.lowercased() == FairPlay.Opponent.chance.rawValue, let last = steps.last, last.next.isKnown, try !rules.won(last.next) else { return steps }
        throw SolverTrouble.odd("no * although chance has a part: every cell where something new may come has to be *", in: "after")
    }

    /// Half a second, and less when their clock runs out.
    private func thinkingTime() -> Double {
        guard let clock = order.clock, let left = desk.reader.lines(reflex.newest, in: clock).lazy.compactMap({ Self.seconds($0.text) }).first else { return Self.engineTime }
        return min(Self.engineTime, max(0.03, left / 40))
    }

    /// "4:07", "1:02:30" or "0:09.4".
    static func seconds(_ text: String) -> Double? {
        let parts = text.filter { !$0.isWhitespace }.split(separator: ":")
        guard (2...3).contains(parts.count), case let numbers = parts.compactMap({ Double($0) }), numbers.count == parts.count else { return nil }
        return numbers.reduce(0) { $0 * 60 + $1 }
    }

    private enum Made { case asExpected, other }

    private func make(_ step: SolverCheck.Step) throws -> Made {
        let gestures = try rules.gestures(step.move), before = state
        for attempt in 0..<3 {
            if attempt == 1, gestures.contains(where: { if case .carry = $0 { true } else { false } }) { drags.toggle() }
            try carryOut(gestures, to: step.next)
            switch try outcome(of: step.next, from: before) {
            case let .became(next):
                state = next
                return .asExpected
            case let .wentOn(next):
                state = next
                return .other
            case .nothing: continue
            }
        }
        throw Stuck(words: "\(step.move.text) changed nothing on the board, however often it was tried. It stands at \(before.text).")
    }

    enum Outcome { case became(BoardState), wentOn(BoardState), nothing }

    /// Another board than the rules say. That happens, as when a page fills something in by itself. Again and again it means that the rules are wrong.
    func surprised(by seen: [[String]], insteadOf next: BoardState) throws -> Outcome {
        // Whose move it is, and all that cannot be seen, would be wrong from then on.
        if rules.hasOther { throw Stuck(words: "The board went to \(BoardState.text(seen)), and by the rules it should be \(next.text). Look at it, and play on from there.") }
        surprises += 1
        guard surprises <= Self.mostSurprises, let other = next.with(seen) else {
            throw SolverTrouble.odd("the board went to \(BoardState.text(seen)), and after says \(next.text)", in: "after")
        }
        return .wentOn(other)
    }

    // MARK: - Pictures

    static func rows(_ cells: [BoardReader.Cell], _ grid: BoardGrid) -> [[String]] {
        stride(from: 0, to: cells.count, by: grid.columns).map { cells[$0..<$0 + grid.columns].map { $0.name ?? "?" } }
    }

    /// What there is by the looks alone.
    func look(_ picture: ColorPicture) -> [BoardReader.Cell] {
        let seen = reader.cells(picture, before: cells, last: last)
        last = (picture, seen)
        return seen
    }

    /// The names of all cells. What is new is read, and learned.
    /// - Parameter next: What the rules say, if they do.
    func known(_ picture: ColorPicture, _ next: BoardState? = nil) -> [BoardReader.Cell] {
        let seen = look(picture)
        // Also where the look says something else than the rules: one of the two is wrong, and that can be read.
        let open = next.map { zip($0.cells.joined(), seen.indices).filter { $0 == BoardState.unknown || $0 != seen[$1].name }.map(\.1) } ?? []
        let read = reader.reading(seen, in: picture, open: Set(open))
        reader = read.reader
        return read.cells
    }

    func unknown(_ index: Int) -> Stuck {
        let cell = reader.grid.cells[index], box = reader.grid.box(cell)
        return Stuck(words: "There is something in row \(cell.row + 1), column \(cell.column + 1), at pixel \(box.midX),\(box.midY), that see has no name for. Look at it, and play on with it in see.")
    }

    /// The newest picture once nothing in the board moves any more. Something that moves for ever has to be read as it is.
    func standsStill(_ hold: Double = BoardPlay.still) throws -> ColorPicture {
        var picture = reflex.newest, since = max(picture.at, reflex.lastAct)
        let frame = reader.grid.frame, limit = reflex.now + Self.longestAnswer
        while reflex.now < limit, reflex.now < since + hold {
            guard let next = try reflex.next(after: picture, until: since + hold) else { break }
            if LookFinder.hasChanged(next, picture, in: frame) { since = reflex.now }
            picture = next
        }
        return picture
    }
}
