import Foundation
import LiveWatchCore
import WispHandsCore
@testable import ReflexCore

/// A game on a made-up page: the truth is a board as plain data, and what the program gets are only drawn pictures of it.
protocol BoardGame {
    var state: BoardState { get }
    /// Cells with the mark of the last move.
    var marked: Set<BoardCell> { get }
    /// Two cells were clicked, or one was dragged to the other.
    mutating func carried(_ from: BoardCell, _ to: BoardCell, isDrag: Bool)
    mutating func clicked(_ cell: BoardCell)
    mutating func typed(_ text: String)
    /// What the page or the other side does by itself after a move, once it is due. Nil for nothing.
    mutating func answers() -> Bool
}

extension BoardGame {
    var marked: Set<BoardCell> { [] }
    mutating func carried(_ from: BoardCell, _ to: BoardCell, isDrag: Bool) {}
    mutating func clicked(_ cell: BoardCell) {}
    mutating func typed(_ text: String) {}
    mutating func answers() -> Bool { false }
}

/// The page, the screen and the clock for one board. A picture every 60th of a second while something moves, which the program gets 10 ms later.
final class BoardWorld<Game: BoardGame>: ReflexClock, ReflexEyes, PictureReading, ReflexActing, @unchecked Sendable {
    var game: Game
    let style: BoardStyle, area: PixelRect
    private(set) var time = 0.0, newest: ColorPicture?
    /// After a move of ours the other side takes so long.
    var pause = 0.4
    /// Pictures with an arrow over the board, as some sites draw them.
    var hasArrows = false
    /// Something beside the board moves all the time.
    var isRestless = false
    /// A row that has become full lights up for so long, as on many a page with sudokus.
    var flash = 0.0
    private var lit: (cells: Set<BoardCell>, until: Double) = ([], 0)
    /// How long a move of the other side was over until the next click of ours.
    private(set) var waits: [Double] = []
    private(set) var clicks = 0
    var isAllowed: () throws -> Void = {}

    private struct Slide { let before: [[String]], after: [[String]], begin: Double }
    private var slides: [Slide] = [], shown: BoardState, serial = 0, frame = 0, isDirty = true
    private var coming: [(picture: ColorPicture, at: Double)] = [], due: Double?, first: BoardCell?, answered: Double?

    init(_ game: Game, _ style: BoardStyle) {
        (self.game, self.style, shown) = (game, style, game.state)
        let side = (style.cell + style.gap) * max(game.state.rows, game.state.columns)
        area = PixelRect(x: 0, y: 10, width: style.left + side + 60, height: style.top + side + 50)
        advance(to: 0.1)
    }

    /// As Claude would name it, some pixels off.
    var call: String {
        let (rows, columns) = (game.state.rows, game.state.columns)
        let boxes = [style.box(0, 0, rows, columns), style.box(rows - 1, columns - 1, rows, columns)], (one, two) = style.isTurned ? (boxes[1], boxes[0]) : (boxes[0], boxes[1])
        return "from:[\(Int(one.midX) + 4),\(Int(one.midY) - 5)],to:[\(Int(two.midX) - 3),\(Int(two.midY) + 6)],turned:\(style.isTurned)"
    }

    func see(_ state: BoardState) -> String {
        let cells = style.isTurned ? state.cells.reversed().map { $0.reversed() } : state.cells
        return "see:[" + cells.map { "\"" + $0.joined(separator: " ") + "\"" }.joined(separator: ",") + "]"
    }

    // MARK: - Time

    func now() -> Double { time }
    func sleep(until moment: Double) { advance(to: moment) }

    func advance(to moment: Double) {
        while time < moment {
            let next = [moment, Double(frame + 1) / 60, due ?? .infinity, coming.first?.at ?? .infinity].filter { $0 > time }.min() ?? moment
            time = next
            if let due, due <= time { answer() }
            if time >= Double(frame + 1) / 60 { draw() }
            while let first = coming.first, first.at <= time { (newest, _) = (first.picture, coming.removeFirst()) }
        }
    }

    /// The other side begins.
    func letsThemMove() { answer() }

    private func answer() {
        due = nil
        if game.answers() { (due, answered) = (nil, time + style.slide) }
        notes()
    }

    private func notes() {
        guard game.state != shown else { return }
        if flash > 0 {
            let full = shown.cells.indices.filter { shown.cells[$0].contains(".") && !game.state.cells[$0].contains(".") }
            if !full.isEmpty { lit = (Set(full.flatMap { row in shown.cells[row].indices.map { BoardCell(row: row, column: $0) } }), time + flash) }
        }
        slides.append(Slide(before: shown.cells, after: game.state.cells, begin: time))
        (shown, isDirty) = (game.state, true)
    }

    private func draw() {
        frame += 1
        slides.removeAll { time > $0.begin + style.slide }
        if !lit.cells.isEmpty, time > lit.until { (lit.cells, isDirty) = ([], true) }
        guard isDirty || !slides.isEmpty || isRestless else { return }
        // One more once everything has come to rest.
        isDirty = !slides.isEmpty
        serial += 1
        let (moving, hidden) = slides.last.map(pieces) ?? ([], [])
        let arrow = hasArrows && serial % 3 == 0 ? (BoardCell(row: 6, column: 1), BoardCell(row: 4, column: 3)) : nil
        coming.append((BoardPainter.picture(shown.cells, style, marked: game.marked, moving: moving, hidden: hidden, arrow: arrow, lit: lit.cells, area: area, at: time, serial: serial), time + 0.01))
    }

    /// What slides from where to where.
    private func pieces(of slide: Slide) -> (moving: [BoardPainter.Moving], hidden: Set<BoardCell>) {
        let (rows, columns) = (slide.before.count, slide.before[0].count), share = style.slide > 0 ? min(1, (time - slide.begin) / style.slide) : 1
        let cells = (0..<rows).flatMap { row in (0..<columns).map { BoardCell(row: row, column: $0) } }
        var left = cells.filter { slide.before[$0.row][$0.column] != slide.after[$0.row][$0.column] }, moving: [BoardPainter.Moving] = [], hidden: Set<BoardCell> = []
        for cell in left where slide.after[cell.row][cell.column] != "." {
            let name = slide.after[cell.row][cell.column]
            guard share < 1, let index = left.firstIndex(where: { slide.before[$0.row][$0.column] == name && slide.after[$0.row][$0.column] != name }) else { continue }
            let from = left.remove(at: index)
            moving.append(.init(name: name, from: style.box(from.row, from.column, rows, columns), to: style.box(cell.row, cell.column, rows, columns), share: share))
            hidden.insert(cell)
        }
        return (moving, hidden)
    }

    // MARK: - Eyes

    func next(after serial: Int, until moment: Double) -> ColorPicture? {
        while true {
            if let newest, newest.serial > serial { return newest }
            guard time < moment else { return nil }
            advance(to: min(moment, time + 1.0 / 120))
        }
    }

    func onPicture(_ hear: @escaping @Sendable (ColorPicture) -> Void) {}
    func lines(_ picture: ColorPicture, in area: PixelRect) -> [SeenWords] { [] }
    func numbers(_ picture: ColorPicture, in area: PixelRect) -> [SeenWords] { [] }

    /// A recognizer that is right about what is written, and says nothing about pieces.
    func cells(_ picture: ColorPicture, _ boxes: [PixelRect]) -> [String?] {
        advance(to: time + 0.02)
        return boxes.map { box in
            guard let cell = cell(box.midX, box.midY), case let name = shown.cells[cell.row][cell.column] else { return nil }
            return name == "." || name == "#" ? "" : style.things == .letters ? name.trimmingCharacters(in: .punctuationCharacters) : nil
        }
    }

    // MARK: - Hands

    private func cell(_ x: Int, _ y: Int) -> BoardCell? {
        let (rows, columns) = (shown.rows, shown.columns)
        for row in 0..<rows { for column in 0..<columns where style.box(row, column, rows, columns).contains(CGPoint(x: x, y: y)) { return BoardCell(row: row, column: column) } }
        return nil
    }

    func mayPress(_ text: String) throws {}

    private func moved() {
        guard game.state != shown else { return }
        if let answered { waits.append(time - answered) }
        (answered, due) = (nil, time + pause)
        notes()
    }

    func click(_ x: Int, _ y: Int) throws {
        clicks += 1
        advance(to: time + 0.002)
        guard let cell = cell(x, y) else { return first = nil }
        game.clicked(cell)
        if let first, first != cell {
            self.first = nil
            game.carried(first, cell, isDrag: false)
        }
        if game.state == shown { first = cell }
        moved()
    }

    func drag(_ from: (x: Int, y: Int), _ to: (x: Int, y: Int)) throws {
        clicks += 1
        advance(to: time + 0.05)
        first = nil
        if let one = cell(from.x, from.y), let two = cell(to.x, to.y) { game.carried(one, two, isDrag: true) }
        moved()
    }

    func press(_ chord: KeyChord) throws { game.typed("\(chord.key)"); moved() }
    func type(_ letters: String) throws { game.typed(letters); moved() }

    // MARK: - Running

    /// Runs one program with that solver, and says what came of it.
    func run(_ script: String, _ solver: (name: String, code: String), seconds: Double = 3_000, given: ColorPicture? = nil, engines: any EngineOpening = NoEngines(), shelf: any SolverKeeping = NoShelf(), unfair: @escaping (String?) -> ReflexRefusal? = { FairPlay.refusal($0, words: []) }) -> (end: ReflexEnd, finding: String?) {
        let parts = ReflexParts(clock: self, eyes: self, reader: self, others: NoSecondEyes(), hands: self, isAllowed: { [unowned self] in try isAllowed() })
        let bench = SolverBench(shelf)
        if !solver.code.isEmpty { bench.tryOut(SolverText(name: solver.name, code: solver.code)) }
        guard let reflex = Reflex(parts, area: area, given: given ?? newest, words: [], seconds: seconds), let program = ReflexScript(reflex, desk: SolverDesk(bench: bench, engines: engines, reader: self, unfair: unfair)) else {
            return (.stopped, nil)
        }
        return (program.run(script) { false }, reflex.finding)
    }
}
