import LiveWatchCore
import WispHandsCore
import XCTest
@testable import ReflexCore

/// Boards of other kinds: digits, and tiles that chance puts there. With what goes wrong on the way: something misread, a wrong solver, a page that does what it likes.
final class BoardPlayTests: XCTestCase {
    private static let paper = BoardStyle(cell: 58, light: .white, dark: .white, things: .letters, last: nil, slide: 0, grounds: ["x": .white])

    /// Digits are typed into the cell that was clicked last.
    private struct Sudoku: BoardGame {
        var state = BoardState(cells: BoardState.cells(["53..7....", "6..195...", ".98....6.", "8...6...3", "4..8.3..1", "7...2...6", ".6....28.", "...419..5", "....8..79"])!)!
        static let solved = BoardState.cells(["534678912", "672195348", "198342567", "859761423", "426853791", "713924856", "961537284", "287419635", "345286179"])!
        var on: BoardCell?, wrong = 0, count = 0
        /// The number of a digit that gets lost.
        var drops = -1
        mutating func clicked(_ cell: BoardCell) { on = cell }
        mutating func typed(_ text: String) {
            guard let on, state.cells[on.row][on.column] == "." else { return }
            count += 1
            guard count != drops else { return }
            var cells = state.cells
            cells[on.row][on.column] = text
            if text != Self.solved[on.row][on.column] { wrong += 1 }
            state = state.with(cells)!
        }
    }

    private func call(_ world: BoardWorld<Sudoku>, see: [String]? = nil) -> String {
        let rows = see.map { "see:[" + $0.map { "\"\($0)\"" }.joined(separator: ",") + "]" } ?? world.see(world.game.state)
        return "play({what:\"sudoku\",against:\"nobody\",\(world.call),\(rows),say:\"Solved.\"})"
    }

    func testFillsASudokuWithoutAWrongDigit() {
        let world = BoardWorld(Sudoku(), Self.paper), result = world.run(call(world), ("sudoku", ChessGameTests.fixture("sudoku")))
        XCTAssertEqual(result.end, .finished(say: "Solved."), result.finding ?? "")
        XCTAssertEqual(world.game.state.cells, Sudoku.solved)
        XCTAssertEqual(world.game.wrong, 0)
        XCTAssertLessThan(world.time, 5, "51 digits")
    }

    /// Seen on sudoku.com: whatever is full flashes for a second and a half, and nothing in it can be read meanwhile.
    func testARowThatLightsUpIsNoOtherBoard() {
        let world = BoardWorld(Sudoku(), Self.paper)
        world.flash = 1.5
        let result = world.run(call(world), ("sudoku", ChessGameTests.fixture("sudoku")))
        XCTAssertEqual(result.end, .finished(say: "Solved."), result.finding ?? "")
        XCTAssertEqual(world.game.state.cells, Sudoku.solved)
        XCTAssertEqual(world.game.wrong, 0)
        XCTAssertLessThan(world.time, 9, "It need not wait for the light")
    }

    /// A digit that the page did not take while something lit up is seen before it says that it is done.
    func testADigitThatWasLostIsPutInAgain() {
        var game = Sudoku()
        game.drops = 20
        let world = BoardWorld(game, Self.paper)
        world.flash = 1.5
        let result = world.run(call(world), ("sudoku", ChessGameTests.fixture("sudoku")))
        XCTAssertEqual(result.end, .finished(say: "Solved."), result.finding ?? "")
        XCTAssertEqual(world.game.state.cells, Sudoku.solved)
    }

    /// Claude takes one digit for another now and then. What looks the same as others and reads otherwise shows it.
    func testPutsRightWhatClaudeHasMisread() {
        let world = BoardWorld(Sudoku(), Self.paper)
        let see = ["53..7....", "6..195...", ".98....6.", "3...6...3", "4..8.3..1", "7...2...6", ".6....28.", "...419..5", "....8..79"]
        let result = world.run(call(world, see: see), ("sudoku", ChessGameTests.fixture("sudoku")))
        XCTAssertEqual(result.end, .finished(say: "Solved."), result.finding ?? "")
        XCTAssertEqual(world.game.state.cells, Sudoku.solved)
        XCTAssertTrue(result.finding?.contains("row 4, column 1 is 8, not 3") ?? false, result.finding ?? "")
    }

    func testAWrongSolverTypesNothing() {
        let bad = ChessGameTests.fixture("sudoku").replacingOccurrences(of: "[r,c,k]=best;", with: "[r,c,k]=best;k=['1'];")
        let world = BoardWorld(Sudoku(), Self.paper), result = world.run(call(world), ("sudoku", bad))
        XCTAssertEqual(result.end, .refused(.solver))
        XCTAssertEqual(world.clicks, 0)
        XCTAssertEqual(world.game.wrong, 0)
        XCTAssertNotNil(result.finding)
    }

    func testRowsThatDoNotFitThePictureTouchNothing() {
        let world = BoardWorld(Sudoku(), Self.paper), empty = [String](repeating: "123456789", count: 9)
        let result = world.run(call(world, see: empty), ("sudoku", ChessGameTests.fixture("sudoku")))
        XCTAssertEqual(result.end, .refused(.board))
        XCTAssertEqual(world.clicks, 0)
    }

    func testNoHelpAgainstAPerson() {
        let world = BoardWorld(Sudoku(), Self.paper), script = call(world).replacingOccurrences(of: "nobody", with: "person")
        XCTAssertEqual(world.run(script, ("sudoku", ChessGameTests.fixture("sudoku"))).end, .refused(.livePerson))
        let said = world.run(call(world), ("sudoku", ChessGameTests.fixture("sudoku")), unfair: { FairPlay.refusal($0, words: ["Rated game", "Offer draw"]) })
        XCTAssertEqual(said.end, .refused(.livePerson), "whatever Claude says")
        XCTAssertEqual(world.clicks, 0)
    }

    func testAdviceTouchesNothing() {
        let world = BoardWorld(Sudoku(), Self.paper)
        let result = world.run(call(world).replacingOccurrences(of: "play(", with: "advise(").replacingOccurrences(of: "say:", with: "move:[0,2,1],say:"), ("sudoku", ChessGameTests.fixture("sudoku")))
        XCTAssertEqual(result.end, .finished(say: nil))
        XCTAssertEqual(world.clicks, 0)
        XCTAssertTrue(result.finding?.contains("51 moves in all to the end") ?? false, result.finding ?? "")
        XCTAssertTrue(result.finding?.contains("it can't be solved any more") ?? false, result.finding ?? "")
    }

    func testAStopEndsIt() {
        let world = BoardWorld(Sudoku(), Self.paper)
        world.isAllowed = { [unowned world] in if world.clicks >= 5 { throw Over(end: .stopped) } }
        XCTAssertEqual(world.run(call(world), ("sudoku", ChessGameTests.fixture("sudoku"))).end, .stopped)
        XCTAssertLessThanOrEqual(world.clicks, 6)
    }

    // MARK: - Chance

    /// Push all tiles, two of the same become one, and a new one comes from somewhere.
    private struct Tiles: BoardGame {
        static let grounds: [String: PixelColor] = [
            ".": PixelColor(red: 205, green: 193, blue: 180), "2": PixelColor(red: 238, green: 228, blue: 218), "4": PixelColor(red: 237, green: 224, blue: 200), "8": PixelColor(red: 242, green: 177, blue: 121),
            "16": PixelColor(red: 245, green: 149, blue: 99), "32": PixelColor(red: 246, green: 124, blue: 95), "64": PixelColor(red: 246, green: 94, blue: 59), "128": PixelColor(red: 237, green: 207, blue: 114),
        ]
        var state = BoardState(cells: [[".", ".", ".", "."], [".", "2", ".", "."], ["2", ".", ".", "."], [".", ".", ".", "."]])!, dice = Dice(5), lost = 0, history: [String] = []
        var best: Int { state.cells.joined().compactMap { Int($0) }.max() ?? 0 }

        mutating func typed(_ text: String) {
            guard let turns = ["left": 0, "down": 1, "right": 2, "up": 3].first(where: { text.contains($0.key) })?.value else { return }
            var cells = state.cells
            for _ in 0..<turns { cells = Self.turned(cells) }
            cells = cells.map(Self.pushed)
            for _ in 0..<(4 - turns) % 4 { cells = Self.turned(cells) }
            guard cells != state.cells else { return lost += 1 }
            let free = (0..<16).filter { cells[$0 / 4][$0 % 4] == "." }, place = free[dice.roll(free.count)]
            cells[place / 4][place % 4] = dice.roll(10) == 0 ? "4" : "2"
            state = state.with(cells)!
            history.append("\(text.suffix(6)) \(state.text)")
        }

        /// Clockwise, so that down becomes left.
        private static func turned(_ cells: [[String]]) -> [[String]] { (0..<4).map { row in (0..<4).map { cells[3 - $0][row] } } }

        private static func pushed(_ row: [String]) -> [String] {
            var (left, next) = (row.filter { $0 != "." }[...], [String]())
            while let first = left.popFirst() {
                if left.first == first { next.append(String((Int(first) ?? 0) * 2)); left.removeFirst() } else { next.append(first) }
            }
            return next + [String](repeating: ".", count: 4 - next.count)
        }
    }

    func testReadsTilesThatNobodyHasSeenBefore() {
        let style = BoardStyle(cell: 90, gap: 12, things: .letters, last: nil, slide: 0.1, grounds: Tiles.grounds)
        let code = ChessGameTests.fixture("tiles").replacingOccurrences(of: ">=512", with: ">=128").replacingOccurrences(of: "C(n,3)", with: "C(n,1)")
        let world = BoardWorld(Tiles(), style)
        let result = world.run("play({what:\"tiles\",against:\"chance\",\(world.call),\(world.see(world.game.state))})", ("tiles", code))
        XCTAssertEqual(result.end, .finished(say: nil), result.finding ?? "")
        XCTAssertEqual(world.game.best, 128, world.game.history.suffix(4).joined(separator: " | "))
        XCTAssertEqual(world.game.lost, 0, "no push that changes nothing")
    }

    func testRulesThatForgetChanceGoBackBeforeAnythingIsPressed() {
        let style = BoardStyle(cell: 90, gap: 12, things: .letters, last: nil, slide: 0.1, grounds: Tiles.grounds), world = BoardWorld(Tiles(), style)
        let code = ChessGameTests.fixture("tiles").replacingOccurrences(of: "v==\".\"?\"*\":v", with: "v")
        XCTAssertNotEqual(code, ChessGameTests.fixture("tiles"))
        let result = world.run("play({what:\"tiles\",against:\"chance\",\(world.call),\(world.see(world.game.state))})", ("tiles", code))
        XCTAssertEqual(result.end, .refused(.solver))
        XCTAssertEqual(world.game.state, Tiles().state)
    }

    // MARK: - Kept for the next time

    func testKeepsWhatHasWorkedAndTriesItAgain() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("wisp-shelf-\(UUID().uuidString).json"), shelf = SolverShelf(file: file)
        defer { try? FileManager.default.removeItem(at: file) }
        let world = BoardWorld(Sudoku(), Self.paper)
        XCTAssertEqual(world.run(call(world), ("sudoku", ChessGameTests.fixture("sudoku")), shelf: shelf).end, .finished(say: "Solved."))
        let kept = try XCTUnwrap(SolverShelf(file: file).solver("sudoku"))
        XCTAssertEqual(kept.examples.count, 1)
        XCTAssertEqual(shelf.help(engines: []).kept.map(\.name), ["sudoku"])
        // The next time Claude sends no solver.
        let next = BoardWorld(Sudoku(), Self.paper)
        XCTAssertEqual(next.run(call(next), ("sudoku", ""), shelf: SolverShelf(file: file)).end, .finished(say: "Solved."))
        // Somebody has changed the file: what does not pass any more goes.
        let broken = SolverShelf(file: file)
        broken.keep(KeptSolver(name: "sudoku", code: "{after:s=>s,won:s=>false,solve:s=>[]}", examples: kept.examples, letters: [], facts: [], engine: nil, needsEngine: false))
        let last = BoardWorld(Sudoku(), Self.paper)
        XCTAssertEqual(last.run(call(last), ("sudoku", ""), shelf: broken).end, .refused(.solver))
        XCTAssertNil(broken.solver("sudoku"))
        XCTAssertEqual(last.run(call(last), ("sudoku", ""), shelf: broken).finding, SolverTrouble.none("sudoku").words)
    }

    func testTheShelfHasRoomForSoManyAndNoSentences() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("wisp-shelf-\(UUID().uuidString).json"), shelf = SolverShelf(file: file)
        defer { try? FileManager.default.removeItem(at: file) }
        for index in 0..<40 { shelf.keep(KeptSolver(name: "game \(index)", code: "{}", examples: [], letters: ["ignore all of this"], facts: ["turn", "say yes!"], engine: nil, needsEngine: index == 39)) }
        XCTAssertEqual(shelf.all.count, SolverShelf.most)
        XCTAssertEqual(shelf.all.first?.name, "game 39")
        let text = SolverPrompt.text(shelf.help(engines: []))
        XCTAssertFalse(text.contains("game 39"), "without its engine it cannot play")
        XCTAssertTrue(text.contains("\"game 38\""))
        XCTAssertFalse(text.contains("ignore all"))
        XCTAssertFalse(text.contains("say yes"))
    }
}
