import LiveWatchCore
import WispHandsCore
import XCTest
@testable import ReflexCore

/// Whole games of chess on drawn boards, with the rules that Claude has written for real (Fixtures, by Sonnet 5.6). The page goes by one of its programs and the player by
/// another one, so a mistake in one of them shows.
final class ChessGameTests: XCTestCase {
    static func fixture(_ name: String) -> String {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/\(name).js")
        return (try? String(contentsOf: file, encoding: .utf8)) ?? ""
    }

    static let start: [String: Any] = ["b": ["rnbqkbnr", "pppppppp", "........", "........", "........", "........", "PPPPPPPP", "RNBQKBNR"], "turn": "w", "c": "KQkq", "ep": "-"]

    /// The rules of the page, with somebody who likes to take and else moves by chance.
    static func page() throws -> SolverRules {
        let code = "(()=>{const O=\(fixture("chess-own"));return {...O,solve(s){const C=CH,n=C.inn(s),V={p:1,n:3,b:3,r:5,q:9,k:0,'.':0};let x=s.dice;const roll=()=>(x=(x*48271+11)%2147483647)/2147483647;"
            + "const all=C.legal(n).map(m=>[V[n.b[m[1]].toLowerCase()]+(m[2]?8:0)+roll()*2.5,C.str(m)]).sort((a,b)=>b[0]-a[0]);return all.length?[all[0][1]]:[]}}})()"
        return SolverRules(try SolverWorld(SolverText(name: "page", code: code)))
    }

    struct Game: BoardGame {
        let rules: SolverRules, weAreWhite: Bool, needsDrag: Bool, instant: Bool
        private(set) var state: BoardState, marked: Set<BoardCell> = [], plies = 0, rejected: [String] = []
        var dice: Dice, longest = 60

        init(_ rules: SolverRules, white: Bool, seed: UInt64, needsDrag: Bool = false, instant: Bool = false, from: [String: Any] = ChessGameTests.start) {
            (self.rules, weAreWhite, self.needsDrag, self.instant, dice) = (rules, white, needsDrag, instant, Dice(seed))
            state = BoardState(from)!
        }

        var isOurs: Bool { (state.facts["turn"] as? String == "w") == weAreWhite }

        mutating func go(_ move: String) -> Bool {
            guard let next = try? rules.after(state, BoardMove(text: move)) else { return false }
            marked = Set(zip(state.cells.joined(), next.cells.joined()).enumerated().filter { $1.0 != $1.1 }.map { BoardCell(row: $0.offset / 8, column: $0.offset % 8) })
            (state, plies) = (next, plies + 1)
            return true
        }

        static func name(_ cell: BoardCell) -> String { "\(Array("abcdefgh")[cell.column])\(8 - cell.row)" }

        mutating func carried(_ from: BoardCell, _ to: BoardCell, isDrag: Bool) {
            guard isOurs, isDrag == needsDrag else { return }
            // This page always makes a queen.
            let move = Self.name(from) + Self.name(to)
            if !go(move), !go(move + "q") { rejected.append("\(move) at \(state.text), ply \(plies)") }
            if instant { _ = answers() }
        }

        mutating func answers() -> Bool {
            guard !isOurs, let move = choose() else { return false }
            return go(move)
        }

        /// What somebody would play here who takes what there is.
        mutating func choose() -> String? {
            let facts = state.facts.merging(["dice": dice.roll(1_000_000) + 1]) { $1 }
            return BoardState(cells: state.cells, beside: facts).flatMap { try? rules.solve($0, within: 2).first?.text }
        }
    }

    /// Plays for us, and compares the position that it is asked about with the truth.
    final class Engine: GameEngine, EngineOpening, @unchecked Sendable {
        var truth: () -> (fen: String, move: String?) = { ("", nil) }
        private(set) var asked = 0, wrong: [String] = []
        /// After so many questions the person takes it away.
        var leaves = Int.max
        private(set) var offers = 0, ends = 0
        func open(_ name: String) -> (any GameEngine)? { asked >= leaves ? nil : self }
        func offer(_ name: String) { offers += 1 }
        func end() { ends += 1 }
        func answer(_ question: EngineQuestion, unless isOver: @escaping () -> Bool) -> EngineAnswer? {
            guard asked < leaves else { return nil }
            asked += 1
            let truth = truth()
            if question.position != truth.fen { wrong.append("\(question.position) and not \(truth.fen)") }
            guard let move = truth.move else { return nil }
            return EngineAnswer(best: move, lines: [.init(moves: [move, "a1a1"], score: 40)])
        }
    }

    private static var handedBack = 0
    /// Without the optimizer drawing and reading take thirty times as long, so the games are short then: `swift test -c release -Xswiftc -enable-testing` plays them out.
    #if DEBUG
    private static let isSlow = true
    #else
    private static let isSlow = false
    #endif

    /// - Returns: How it ended, and how many positions were read wrong.
    @discardableResult
    static func play(
        _ style: BoardStyle, white: Bool = true, seed: UInt64 = 1, needsDrag: Bool = false, instant: Bool = false, arrows: Bool = false, isRestless: Bool = false, longest: Int = 60, leaves: Int = .max, code: String = "chess-engine",
        file: StaticString = #filePath, line: UInt = #line
    ) throws -> (world: BoardWorld<Game>, engine: Engine) {
        let longest = isSlow ? min(longest, 5) : longest
        var game = Game(try page(), white: white, seed: seed, needsDrag: needsDrag, instant: instant)
        game.longest = longest
        let world = BoardWorld(game, style), engine = Engine()
        (world.hasArrows, world.isRestless, engine.leaves) = (arrows, isRestless, leaves)
        engine.truth = { [unowned world] in ((try? world.game.rules.position(world.game.state)) ?? "", world.game.choose().map { $0.count > 4 ? $0.prefix(4) + "q" : $0 }) }
        world.isAllowed = { [unowned world] in if world.game.plies >= longest { throw Over(end: .stopped) } }
        let have = "have:{turn:\"w\",castle:\"KQkq\",c:\"KQkq\",ep:\"-\"}", first = white ? "" : ",first:\"them\""
        let given = world.newest
        if !white { world.advance(to: 0.2); world.letsThemMove(); world.advance(to: 0.2) }
        let result = world.run("play({what:\"chess\",against:\"computer\",\(world.call),\(world.see(BoardState(start)!)),\(have)\(first)})", ("chess", fixture(code)), given: given, engines: engine)
        let isThrough = result.end == .stopped && world.game.plies >= longest || result.end == .finished(say: nil)
        // An arrow can hide both ends of a move. Then it goes back to Claude, or clicks once more, and never takes the board for another one.
        if arrows, longest > 60 { handedBack += isThrough ? 0 : 1 } else {
            XCTAssertEqual(world.game.rejected, [], "seed \(seed)", file: file, line: line)
            XCTAssertTrue(isThrough, "seed \(seed): \(result.end) after \(world.game.plies): \(result.finding ?? "")", file: file, line: line)
        }
        XCTAssertEqual(engine.wrong, [], "seed \(seed)", file: file, line: line)
        return (world, engine)
    }

    func testClaudesRulesOfChessGiveTheKnownNumbers() throws {
        let all: [(String, String, String, [Int])] = [
            ("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR", "w", "KQkq", [20, 400, 8_902]), ("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R", "w", "KQkq", [48, 2_039]),
            ("8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8", "w", "-", [14, 191, 2_812]), ("r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1", "w", "kq", [6, 264, 9_467]),
            ("rnbq1k1r/pp1Pbppp/2p5/8/2B5/8/PPP1NnPP/RNBQK2R", "w", "KQ", [44, 1_486]),
        ]
        for name in ["chess-engine", "chess-own"] {
            let rules = SolverRules(try SolverWorld(SolverText(name: name, code: Self.fixture(name))))
            for (rows, turn, castle, wanted) in all {
                let cells = rows.split(separator: "/").map { $0.flatMap { $0.wholeNumberValue.map { [String](repeating: ".", count: $0) } ?? [String($0)] } }
                var level = [try XCTUnwrap(BoardState(cells: cells, beside: ["turn": turn, "castle": castle, "c": castle, "ep": "-"]))]
                for count in wanted {
                    level = try level.flatMap(rules.replies)
                    XCTAssertEqual(level.count, count, "\(name) \(rows)")
                }
            }
        }
    }

    func testPlaysOnEveryKindOfBoard() throws {
        for (index, style) in BoardStyle.chess.enumerated() {
            let game = try Self.play(style, white: !style.isTurned, seed: UInt64(index) + 1)
            XCTAssertGreaterThanOrEqual(game.world.game.plies, Self.isSlow ? 4 : 20)
        }
    }

    func testABoardThatWantsPiecesDragged() throws { try Self.play(BoardStyle.chess[1], white: false, needsDrag: true, longest: 16) }
    func testAnOtherSideThatAnswersAtOnce() throws { try Self.play(BoardStyle.chess[0], instant: true, longest: 40) }
    /// Seen on lichess.org: the page around the board never stands still.
    func testAPageThatMovesAllTheTime() throws {
        let game = try Self.play(BoardStyle.chess[0], isRestless: true, longest: 12)
        XCTAssertLessThan(game.world.waits.max() ?? 0, 1)
    }

    func testArrowsOverTheBoard() throws { try Self.play(BoardStyle.chess[0], arrows: true, longest: 24) }

    func testGoesOnByItsOwnMovesOnceTheEngineIsGone() throws {
        let game = try Self.play(BoardStyle.chess[0], longest: 12, leaves: 2, code: "chess-own")
        XCTAssertEqual(game.engine.asked, 2)
        XCTAssertEqual(game.engine.offers, 1)
        XCTAssertGreaterThan(game.engine.ends, 0)
    }

    /// `WISP_SOLVER_GAMES=200` plays so many, on all boards.
    func testNoPositionIsReadWrongInManyGames() throws {
        let count = ProcessInfo.processInfo.environment["WISP_SOLVER_GAMES"].flatMap(Int.init) ?? (Self.isSlow ? 1 : 6)
        var positions = 0, waits: [Double] = []
        for seed in 1...count {
            let style = BoardStyle.chess[seed % BoardStyle.chess.count]
            let game = try Self.play(style, white: seed % 3 != 0, seed: UInt64(seed) * 77, instant: seed % 7 == 0, arrows: seed % 5 == 0, longest: count > 6 ? 120 : 30)
            positions += game.engine.asked
            waits += game.world.waits
        }
        let sorted = waits.sorted()
        print("G \(count) games, \(Self.handedBack) handed back, \(positions) positions, from the end of their move to ours without the engine: \(sorted.isEmpty ? 0 : sorted[sorted.count / 2]) s")
    }
}
