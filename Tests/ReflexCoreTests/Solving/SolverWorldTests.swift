import WispHandsCore
import XCTest
@testable import ReflexCore

/// A solver by itself: that it runs closed in and with an end, and that nothing wrong passes the rules.
final class SolverWorldTests: XCTestCase {
    /// Lamps that turn over with their neighbors, as in the prompt.
    static let lamps = """
    {after(s,m){let b=s.b.map(r=>[...r]),[r,c]=m;if(!b[r]?.[c])return null;for(let [y,x] of [[r,c],[r-1,c],[r+1,c],[r,c-1],[r,c+1]])if(b[y]?.[x])b[y][x]=b[y][x]=="o"?".":"o";return {...s,b}},\
    won:s=>s.b.every(r=>r.every(x=>x==".")),\
    solve(s){let h=s.b.length,w=s.b[0].length;for(let n=0;n<1<<w;n++){let t=s,all=[];for(let r=0;r<h;r++)for(let c=0;c<w;c++)if(r?t.b[r-1][c]=="o":n>>c&1){all.push([r,c]);t=this.after(t,[r,c])}if(this.won(t))return all}return []},\
    tests:[{b:["o.","oo"]}]}
    """

    private func world(_ code: String) throws -> SolverWorld { try SolverWorld(SolverText(name: "test", code: code)) }
    private func check(_ code: String) throws -> SolverCheck { SolverCheck(rules: SolverRules(try world(code))) }
    private func trouble(_ work: () throws -> some Any) -> SolverTrouble? {
        do { _ = try work(); return nil } catch { return error as? SolverTrouble }
    }

    func testSolvesOnPaperBeforeAnythingIsTouched() throws {
        let check = try check(Self.lamps), state = try XCTUnwrap(BoardState(cells: [["o", ".", "o"], [".", ".", "."], [".", "o", "."]]))
        try check.passesTests()
        let plan = try check.plan(from: state)
        XCTAssertTrue(try check.rules.won(try XCTUnwrap(plan.last).next))
        XCTAssertEqual(try check.rules.gestures(plan[0].move).count, 1)
    }

    func testAMoveAgainstTheRulesNeverPasses() throws {
        let code = "{after(s,m){let b=s.b.map(r=>[...r]);if(b[0].includes(m[2]))return null;b[m[0]][m[1]]=m[2];return {...s,b}},won:s=>!s.b[0].includes('.'),solve:s=>[[0,1,'2'],[0,2,'1']]}"
        let state = try XCTUnwrap(BoardState(cells: [["1", ".", "."]])), found = trouble { try check(code).plan(from: state) }
        XCTAssertEqual(found, .breaksRules(move: "[0,2,1]", number: 2, from: "12."))
    }

    func testAPuzzleHasToEndSolved() throws {
        let state = try XCTUnwrap(BoardState(cells: [[".", "."]])), begin = "{after(s,m){let b=s.b.map(r=>[...r]);b[0][m[1]]='x';return {...s,b}},"
        XCTAssertEqual(trouble { try check(begin + "won:s=>s.b[0].every(x=>x=='y'),solve:s=>s.b[0][0]=='.'?[[0,0],[0,1]]:[]}").plan(from: state) }, .notSolved("xx"))
        XCTAssertEqual(trouble { try check(begin + "won:s=>false,solve:s=>[]}").plan(from: state) }, .noMove(".."))
        XCTAssertEqual(trouble { try check(begin + "won:s=>false,solve:s=>[[0,0]]}").plan(from: state) }, .notSolved("x."), "it goes round in circles")
    }

    func testStopsAtWhatNobodyCanKnow() throws {
        let code = "{after:(s,m)=>({...s,b:[['2','*']]}),won:s=>false,solve:s=>['left','left']}", state = try XCTUnwrap(BoardState(cells: [["2", "."]]))
        XCTAssertEqual(try check(code).plan(from: state).map(\.move.text), ["left"])
    }

    func testCountsPositionsWhereTheNumbersAreKnown() throws {
        let code = "{after:(s,m)=>s,solve:s=>[],replies:s=>s.b[0].flatMap((x,i)=>x=='.'?[{...s,b:[s.b[0].map((y,j)=>j==i?'x':y)]}]:[]),tests:[{b:['...'],n:[3,NUMBER]}]}"
        XCTAssertNil(trouble { try check(code.replacingOccurrences(of: "NUMBER", with: "6")).passesTests() })
        XCTAssertEqual(trouble { try check(code.replacingOccurrences(of: "NUMBER", with: "7")).passesTests() }, .wrongCount(got: 6, wanted: 7, after: 2))
    }

    // MARK: - Closed in

    func testHasNoWayOut() throws {
        for name in ["fetch", "XMLHttpRequest", "require", "process", "setTimeout", "WebAssembly", "eval", "Function", "console", "importScripts"] {
            let world = try world("{after:(s,m)=>typeof \(name)=='undefined'?s:null,solve:s=>[]}")
            XCTAssertNotNil(try world.call(.after, ["{}", "0"], within: 1), name)
        }
    }

    func testEndsWhatNeverEndsAndWhatTakesAllMemory() throws {
        let begin = Date(), slow = try world("{after:s=>s,solve(s){for(;;);}}")
        XCTAssertEqual(trouble { try slow.call(.solve, ["{}"], within: 0.3) }, .tooSlow(0.3, in: "solve"))
        XCTAssertLessThan(Date().timeIntervalSince(begin), 2)
        XCTAssertNotNil(try slow.call(.after, ["{}"], within: 1), "the rules still answer")
        let large = try world("{after:s=>s,solve(s){let a=[];for(;;)a.push(new Array(1e5).fill(1.5))}}")
        XCTAssertEqual(trouble { try large.call(.solve, ["{}"], within: 20) }, .tooMuch(in: "solve"))
    }

    func testStopsWithTheTask() throws {
        let world = try world("{after:s=>s,solve(s){for(;;);}}"), begin = Date()
        XCTAssertEqual(trouble { try world.call(.solve, ["{}"], within: 30, isOver: { Date().timeIntervalSince(begin) > 0.2 }) }, .stopped)
        XCTAssertLessThan(Date().timeIntervalSince(begin), 2)
    }

    func testSaysWhatIsMissingOrWrong() {
        XCTAssertEqual(trouble { try world("{solve:s=>[]}") }, .missing("after"))
        XCTAssertEqual(trouble { try world("{after:s=>s}") }, .missing("solve"))
        XCTAssertEqual(trouble { try world("{after:(s=>s") }.map { if case .broken = $0 { true } else { false } }, true)
        XCTAssertNil(trouble { try world("{after:s=>s,fen:s=>'x',engine:'stockfish'}") })
    }

    /// What stands on a board goes in as data.
    func testNothingOnABoardIsRun() throws {
        let world = try world("{after:(s,m)=>({...s,b:[[s.b[0][0],typeof x]]}),solve:s=>[]}")
        let state = try XCTUnwrap(BoardState(cells: [["\");x=1//", "\u{2028}'"]]))
        XCTAssertEqual(try SolverRules(world).after(state, BoardMove(json: "0"))?.cells, [["\");x=1//", "undefined"]])
    }

    func testReadsRowsAsClaudeWritesThem() {
        XCTAssertEqual(BoardState.cells(["ab", "c."]), [["a", "b"], ["c", "."]])
        XCTAssertEqual(BoardState.cells(["2 . 128", ". 4 ."]), [["2", ".", "128"], [".", "4", "."]])
        XCTAssertEqual(BoardState.cells([[1, 0], ["x", 2]] as [[Any]]), [["1", "0"], ["x", "2"]])
        XCTAssertNil(BoardState.cells(["ab", "c"]))
    }

    func testReadsWhatAHandDoes() throws {
        let list = { (json: String) in BoardGesture.list(try! JSONSerialization.jsonObject(with: Data(json.utf8), options: .fragmentsAllowed)) }
        XCTAssertEqual(list("[1,2]"), [.click(BoardCell(row: 1, column: 2))])
        XCTAssertEqual(list("[[1,2],{\"type\":7}]"), [.click(BoardCell(row: 1, column: 2)), .type("7")])
        XCTAssertEqual(list("[[1,2,3,4],{\"pick\":\"Q\"}]"), [.carry(BoardCell(row: 1, column: 2), to: BoardCell(row: 3, column: 4)), .pick("Q")])
        XCTAssertEqual(list("{\"key\":\"left\"}"), [.key("left")])
        XCTAssertNil(list("[[1,2],\"left\"]"))
        XCTAssertNil(list("[-1,2]"))
    }

    // MARK: - The words of an engine

    func testUCI() {
        var talk = UCITalk()
        XCTAssertNil(talk.take("info depth 9 seldepth 12 multipv 1 score cp 34 nodes 9 pv e2e4 e7e5 g1f3"))
        XCTAssertNil(talk.take("info depth 9 multipv 2 score mate -3 pv d2d4 xx d7d5"))
        XCTAssertNil(talk.take("bestmove (none)"))
        XCTAssertNil(talk.take("bestmove ../../x"))
        XCTAssertEqual(talk.take("bestmove e2e4 ponder e7e5"), EngineAnswer(best: "e2e4", lines: [.init(moves: ["e2e4", "e7e5", "g1f3"], score: 34), .init(moves: ["d2d4"], mate: -3)]))
        let weak = UCITalk.question(EngineQuestion(position: "x", seconds: 0.5, level: 600), options: ["UCI_LimitStrength", "UCI_Elo", "Skill Level"])
        XCTAssertTrue(weak.contains("setoption name Skill Level value 0"))
        XCTAssertEqual(weak.last, "go movetime 500 depth 2")
        XCTAssertTrue(UCITalk.question(EngineQuestion(position: "x", seconds: 1, level: 1_800), options: ["UCI_LimitStrength", "UCI_Elo"]).contains("setoption name UCI_Elo value 1800"))
    }

    func testClocks() {
        XCTAssertEqual(BoardPlay.seconds("4:07"), 247)
        XCTAssertEqual(BoardPlay.seconds("0:09.4"), 9.4)
        XCTAssertEqual(BoardPlay.seconds("1:02:30"), 3_750)
        XCTAssertNil(BoardPlay.seconds("Anna"))
    }
}
