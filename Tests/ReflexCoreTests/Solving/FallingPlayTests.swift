import LiveWatchCore
import WispHandsCore
import XCTest
@testable import ReflexCore

/// Games in which something falls while one thinks, on made-up pages: pieces of several shapes and looks, lost keys, and a page that gets faster.
final class FallingPlayTests: XCTestCase {
    private let code = ChessGameTests.fixture("falling")
    private static let light = FallingStyle(cell: 24, ground: PixelColor(red: 250, green: 250, blue: 246), other: PixelColor(red: 226, green: 230, blue: 236), line: nil, colors: [PixelColor(red: 40, green: 70, blue: 120)],
                                            ghost: .outline, flash: 0.5, keys: ["left": "a", "right": "d", "turn": "w", "drop": "s"], showsNext: true)

    private func plays(_ style: FallingStyle, rows: Int = 40, seed: Int = 1, _ line: UInt = #line) -> FallingWorld {
        let world = FallingWorld(style, seed: seed)
        world.goal = rows
        let result = world.run(world.call(), code)
        XCTAssertGreaterThanOrEqual(world.lines, rows, "\(result) after \(world.pieces) pieces", line: line)
        XCTAssertEqual(result.end, .finished(say: "\(world.lines) rows."), result.finding ?? "", line: line)
        print("F \(world.lines) rows, \(world.pieces) pieces, \(world.time) s, \(world.pressed) keys: \(result.finding ?? "")")
        return world
    }

    func testClearsFortyRows() { for seed in 1...3 { _ = plays(FallingStyle(), seed: seed) } }

    func testAnotherLookAndOtherKeys() { for seed in 1...2 { _ = plays(Self.light, seed: seed) } }

    func testKeysThatGetLost() {
        var style = FallingStyle()
        style.loses = 12
        _ = plays(style)
    }

    func testAKeyThatOnlyGoesFaster() {
        var style = FallingStyle()
        (style.isSoft, style.ghost) = (true, .none)
        _ = plays(style, rows: 20)
    }

    func testWithoutADropKeyItWaits() {
        var style = FallingStyle()
        (style.keys["drop"], style.row) = (nil, 0.1)
        _ = plays(style, rows: 10)
    }

    /// How fast it may get. Whoever reads the log sees where it ends.
    func testKeepsUpWhenItGetsFast() {
        var style = FallingStyle()
        (style.row, style.faster) = (0.1, 1)
        _ = plays(style)
        style.row = 0.05
        _ = plays(style, rows: 20)
    }

    /// Where it ends, for whoever wants to know: WISP_FALLING_SPEEDS=1.
    func testHowFastItMayGet() throws {
        guard ProcessInfo.processInfo.environment["WISP_FALLING_SPEEDS"] != nil else { throw XCTSkip("only when asked for") }
        for (row, faster) in [(0.05, 1), (0.033, 1), (0.025, 1), (0.0167, 1), (0.008, 1), (0.8, 0.8)] {
            for seed in 1...3 {
                var style = FallingStyle()
                (style.row, style.faster) = (row, faster)
                let world = FallingWorld(style, seed: seed)
                world.goal = 200
                _ = world.run(world.call(), code, seconds: 290)
                print("F row \(row) x\(faster): \(world.lines) rows, \(world.pieces) pieces, \(Int(world.time)) s, last at \(world.rowTime) s a row, over: \(world.isOver && world.lines < 200)")
            }
        }
    }

    /// As play.tetris.com does it: found there on 30 December 2026.
    func testAPageWithLightAndKeysThatStick() {
        var style = FallingStyle()
        (style.sticks, style.hasTrail, style.ghost, style.showsNext) = (true, true, .outline, true)
        _ = plays(style)
    }

    /// As chvin.github.io/react-tetris does it: one color, and only the lowest row of a new piece can be seen for a while.
    func testPiecesThatComeInFromAbove() {
        var style = FallingStyle(ground: PixelColor(red: 139, green: 153, blue: 118), colors: [PixelColor(red: 35, green: 38, blue: 32)], ghost: .none)
        style.comesIn = true
        _ = plays(style)
        style.showsNext = true
        XCTAssertLessThan(plays(style).time, 60, "What was shown as the next one says how it goes on")
    }

    /// As simonlc.github.io/tetr.js does it: a new piece cannot be seen at all, only the place where it would land, and keys count if they are down when it looks.
    func testPiecesThatBeginOutOfSight() {
        var style = FallingStyle(ground: PixelColor(red: 0, green: 0, blue: 0), line: nil, ghost: .gray, flash: 0)
        (style.hides, style.asksForKeys, style.showsNext) = (true, true, true)
        XCTAssertLessThan(plays(style).time, 60)
    }

    /// Claude often gives an example or two, and not every piece that there is.
    func testATestForOnePieceIsEnough() {
        let some = code.components(separatedBy: "tests:")[0] + "tests:[{b:Array(20).fill(\"..........\"),p:[[0,3],[0,4],[0,5],[0,6]]}]}", world = FallingWorld(FallingStyle())
        world.goal = 40
        let result = world.run(world.call(), some)
        XCTAssertGreaterThanOrEqual(world.lines, 40, "\(result)")
    }

    func testOtherShapes() {
        var style = FallingStyle()
        style.shapes = [["###"], ["#.", "##"], ["##"], ["#"], ["##", "##", "#."]]
        let tests = "tests:[[[0,4],[0,5],[0,6]],[[0,4],[1,4],[1,5]],[[0,4],[0,5]],[[0,4]],[[0,4],[0,5],[1,4],[1,5],[2,4]]].map(p=>({b:Array(20).fill(\"..........\"),p}))}"
        let world = FallingWorld(style)
        world.goal = 15
        let result = world.run(world.call(), code.components(separatedBy: "tests:")[0] + tests)
        XCTAssertGreaterThanOrEqual(world.lines, 15, "\(result)")
    }

    // MARK: - Ends

    func testSaysHowFarItGotWhenTheTimeIsUp() {
        let world = FallingWorld(FallingStyle()), result = world.run(world.call(), code, seconds: 20)
        XCTAssertEqual(result.end, .finished(say: "\(world.lines) rows."), result.finding ?? "")
        XCTAssertGreaterThan(world.pieces, 15)
        XCTAssertTrue(result.finding?.contains("the game goes on") ?? false)
    }

    func testAStopEndsIt() {
        let world = FallingWorld(FallingStyle())
        world.isAllowed = { [unowned world] in if world.pressed >= 9 { throw Over(end: .stopped) } }
        XCTAssertEqual(world.run(world.call(), code).end, .stopped)
        XCTAssertLessThanOrEqual(world.pressed, 9)
    }

    /// While they talk to Wisp it waits, and the piece is elsewhere afterwards.
    func testGoesOnAfterTheyHaveTalked() {
        let world = FallingWorld(FallingStyle())
        var talks = [30, 60, 90]
        world.isAllowed = { [unowned world] in if let first = talks.first, world.pressed >= first { talks.removeFirst(); world.advance(to: world.time + 2.5) } }
        world.goal = 15
        let result = world.run(world.call(), code)
        XCTAssertGreaterThanOrEqual(world.lines, 15, "\(result)")
    }

    // MARK: - On paper

    func testABadSolverPressesNothing() {
        for (old, new) in [("while(ok(y+1))y++;", ""), ("sort((a,b)=>b[0]-a[0])", "sort((a,b)=>a[0]-b[0])"), ("[y+r,x+c]);out", "[y+r,x+c]).slice(1);out")] {
            let world = FallingWorld(FallingStyle()), bad = code.replacingOccurrences(of: old, with: new)
            XCTAssertNotEqual(bad, code)
            let result = world.run(world.call(), bad)
            XCTAssertEqual(result.end, .refused(.solver), result.finding ?? "")
            XCTAssertEqual(world.pressed, 0)
        }
    }

    func testKeysHaveToMakeSense() {
        let world = FallingWorld(FallingStyle())
        XCTAssertEqual(world.run(world.call().replacingOccurrences(of: "left:", with: "links:"), code).end, .refused(.solver))
        XCTAssertEqual(world.pressed, 0)
    }

    func testReadsTheNextPiece() throws {
        let world = FallingWorld(Self.light), shapes = Set(FallingRules(SolverRules(try SolverWorld(SolverText(name: "falling", code: code)))).shapes.flatMap(\.turns))
        let next = FallingPreview.shape(try XCTUnwrap(world.newest), PixelRect(x: 400, y: 60, width: 140, height: 100), among: shapes)
        XCTAssertEqual(next?.cells.count, 4)
        XCTAssertEqual(next.map { Set($0.cells.keys) }, Set(Self.light.shapes[world.following].enumerated().flatMap { r, row in row.enumerated().filter { $0.element == "#" }.map { BoardCell(row: r, column: $0.offset) } }))
    }
}
