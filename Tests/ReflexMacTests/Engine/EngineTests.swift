import ReflexCore
import XCTest
@testable import ReflexMac

/// Engines as real processes, with made-up programs in place of Stockfish and of Homebrew.
final class EngineTests: XCTestCase {
    private var folder = URL(fileURLWithPath: "/")
    private var defaults = UserDefaults()
    private let start = EngineQuestion(position: "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", seconds: 0.1)

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("wisp-engine-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defaults = try XCTUnwrap(UserDefaults(suiteName: folder.lastPathComponent))
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: folder.lastPathComponent)
        try FileManager.default.removeItem(at: folder)
    }

    private func program(_ name: String, _ body: String) throws -> URL {
        let file = folder.appendingPathComponent(name)
        try ("#!/bin/sh\n" + body).write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        return file
    }

    /// Says hello, and to each question what stands there.
    private func talking(_ answer: String) -> String {
        """
        while read -r line; do case "$line" in
        uci) echo "id name Made up"; echo "option name Skill Level type spin default 20"; echo uciok;;
        isready) echo readyok;;
        go*) \(answer);;
        quit) exit 0;;
        esac; done
        """
    }

    private func shop(brew: String? = nil, _ ask: @escaping EngineShop.Ask = { _ in false }) -> EngineShop {
        EngineShop(folders: [folder.path], brews: brew.map { [$0] } ?? [], defaults: defaults, ask: ask)
    }

    func testAsksAndEnds() throws {
        let engine = try XCTUnwrap(UCIEngine(program("a", talking("echo info depth 3 score cp 20 pv e2e4 e7e5; echo bestmove e2e4"))))
        XCTAssertEqual(engine.answer(start) { false }, EngineAnswer(best: "e2e4", lines: [.init(moves: ["e2e4", "e7e5"], score: 20)]))
        let process = engine.identifier
        engine.end()
        XCTAssertEqual(kill(process, 0), -1, "it is gone")
    }

    /// The person may take it away in the middle of a game.
    func testAnEngineThatGoesAwayIsNoAnswerAndNoCrash() throws {
        let engine = try XCTUnwrap(UCIEngine(program("a", talking("exit 1"))))
        XCTAssertNil(engine.answer(start) { false })
        for _ in 0..<3 { XCTAssertNil(engine.answer(start) { false }) }
        let killed = try XCTUnwrap(UCIEngine(program("b", talking("echo bestmove e2e4"))))
        kill(killed.identifier, SIGKILL)
        XCTAssertNil(killed.answer(start) { false })
    }

    func testOneThatHangsOrTalksNonsenseIsLeft() throws {
        let begin = Date(), hanging = try XCTUnwrap(UCIEngine(program("a", talking("sleep 30"))))
        XCTAssertNil(hanging.answer(start) { false })
        hanging.end()
        XCTAssertLessThan(Date().timeIntervalSince(begin), 6)
        let odd = try XCTUnwrap(UCIEngine(program("b", talking("echo bestmove 'rm -rf /'"))))
        XCTAssertNil(odd.answer(start) { false })
        XCTAssertNil(UCIEngine(try program("c", "exit 0")))
        XCTAssertNil(UCIEngine(folder.appendingPathComponent("nothing")))
    }

    func testAStopEndsTheWait() throws {
        let engine = try XCTUnwrap(UCIEngine(program("a", talking("sleep 30")))), begin = Date()
        XCTAssertNil(engine.answer(EngineQuestion(position: "x", seconds: 60)) { Date().timeIntervalSince(begin) > 0.2 })
        XCTAssertLessThan(Date().timeIntervalSince(begin), 2)
        engine.end()
    }

    /// Only where the real one is installed.
    func testTheRealOneIfItIsThere() throws {
        let engine = try XCTUnwrap(EngineCatalog.engine("stockfish"))
        guard let path = EngineCatalog.path(of: engine) else { throw XCTSkip("Stockfish is not on this Mac") }
        for round in 0..<8 {
            let running = try XCTUnwrap(UCIEngine(path), "\(round)"), begin = Date()
            let answer = try XCTUnwrap(running.answer(EngineQuestion(position: "r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5Q2/PPPP1PPP/RNB1K1NR w KQkq - 0 1", seconds: 0.1, lines: 2)) { false }, "\(round)")
            XCTAssertEqual(answer.best, "f3f7")
            XCTAssertEqual(answer.lines.first?.mate, 1)
            XCTAssertLessThan(Date().timeIntervalSince(begin), 1.5)
            running.end()
        }
    }

    // MARK: - Which ones, and how one gets there

    func testOnlyThoseOfTheListAreEverStarted() throws {
        _ = try program("evil", talking("echo bestmove e2e4"))
        XCTAssertNil(shop().open("evil"))
        XCTAssertNil(shop().open("../evil"))
        XCTAssertNil(shop().open("stockfish"), "it is not there")
        XCTAssertEqual(shop().installed, [])
        _ = try program("stockfish", talking("echo bestmove e2e4"))
        XCTAssertEqual(shop().installed, ["stockfish"])
        XCTAssertNotNil(shop().open("Stockfish")?.answer(start) { false })
    }

    func testThePathOfThePersonCounts() throws {
        let own = try program("sf-dev", talking("echo bestmove d2d4"))
        defaults.set(own.path, forKey: "engine.stockfish")
        XCTAssertEqual(shop().open("stockfish")?.answer(start) { false }?.best, "d2d4")
    }

    func testNothingIsFetchedWithoutAYes() async throws {
        let mark = folder.appendingPathComponent("called"), brew = try program("brew", "echo \"$@\" >> '\(mark.path)'").path
        let asked = Counter(), no = shop(brew: brew) { _ in asked.add(); return false }
        no.offer("stockfish")
        no.offer("evil")
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(asked.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: mark.path))
        let later = shop(brew: brew) { _ in asked.add(); return true }
        later.offer("stockfish")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(asked.count, 1, "a no lasts")
    }

    func testOneYesGetsItWhileTheGameGoesOn() async throws {
        let program = try self.program("made", talking("echo bestmove e2e4")).path, target = folder.path + "/stockfish", mark = folder.path + "/called"
        let brew = try self.program("brew", "echo \"$@\" > '\(mark)'; sleep 0.3; cp '\(program)' '\(target)'").path
        let shop = shop(brew: brew) { engine in engine.license == "GPL 3.0" }, begin = Date()
        shop.offer("stockfish")
        XCTAssertLessThan(Date().timeIntervalSince(begin), 0.1, "nobody waits")
        XCTAssertNil(shop.open("stockfish"))
        for _ in 0..<50 where shop.installed.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertNotNil(shop.open("stockfish"))
        XCTAssertEqual(try String(contentsOfFile: mark, encoding: .utf8), "install --formula stockfish\n")
    }
}

private final class Counter: @unchecked Sendable {  // guarded by `lock`
    private let lock = NSLock()
    private var held = 0
    var count: Int { lock.withLock { held } }
    func add() { lock.withLock { held += 1 } }
}
