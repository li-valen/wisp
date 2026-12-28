import HeadStartCore
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// The volume, copying, opening and typing in the middle of an answer, and while the companion is hidden.
@MainActor
final class OpenBesideTests: TogetherTestCase {
    private final class Device: @unchecked Sendable {
        private let lock = NSLock()
        private var now = SoundLevel(volume: 0.5, isMuted: false)
        var level: SoundLevel { get { lock.withLock { now } } set { lock.withLock { now = newValue } } }
    }

    private static let mark = "@circle 100 100 80 40 \"Share\"\n"
    private let hands = NotedHands(), device = Device()

    private func app(hearing words: String? = nil) async throws -> AppState {
        let app = try await wisp(hands, hearing: words)
        app.instant.knob = SoundKnob(level: { [device] in device.level }, turn: { [device, isMuted] level in
            device.level = level
            isMuted.withLock { $0 = level.isMuted == true }
            return true
        })
        return app
    }

    /// Asks something with an answer that goes on for half a minute, and returns while Wisp talks.
    private func talking(_ app: AppState, _ opening: String = "") async throws {
        (StubAPI.answer, StubAPI.pace) = ([opening + "First this. "] + Array(repeating: "Then that. ", count: 100), 0.3)
        app.ask("How does it work?")
        try await eventually("it talks") { self.heard.all.contains("First this.") && app.phase == .speaking }
    }

    private func write(_ app: AppState) async throws {
        let lines = (1 ... 30).map { "@text \"- Thing \($0)\"\n" }
        (StubAPI.answer, StubAPI.pace) = (["@board text \"Trip\"\n"] + lines + ["Thirty things."], 0.05)
        app.ask("Write me a packing list")
        try await eventually("it writes") { app.drawings.boards.first?.page?.lines.count ?? 0 > 5 }
    }

    private func hold(_ app: AppState) async throws {
        app.beginListening()
        try await Task.sleep(for: .milliseconds(700))
        app.finishListening()
    }

    private func goesOn(_ app: AppState, line: UInt = #line) async throws {
        let said = heard.all.count
        try await eventually("it goes on (line \(line))") { app.phase == .speaking && self.heard.all.count > said + 1 }
        XCTAssertEqual(app.diary.book.entries.count, 0, "and is not over", line: line)
    }

    // MARK: - The volume

    /// The words are for the sound only as long as nothing is written that could be softer.
    func testMakeItSofterIsAboutTheTextThatIsWritten() async throws {
        let app = try await app(hearing: "Make it softer")
        try await write(app)
        (StubAPI.answer, StubAPI.pace) = (["It is softer now."], 0)
        try await hold(app)
        try await eventually("Claude was asked") { StubAPI.questions.count == 2 }
        try await finish(app)
        XCTAssertEqual(device.level.volume, 0.5)
        await app.shutdown()
    }

    // MARK: - Copying

    /// The panel still shows the answer before. Whoever clicks there now wants the one that they are waiting for.
    func testTheButtonInThePanelWaitsAsWell() async throws {
        let app = try await app()
        try await write(app)
        XCTAssertEqual(app.copyFromPanel(), AppState.wordsForLater)
        XCTAssertEqual(copied, [])
        try await finish(app)
        XCTAssertEqual(copied.map { $0.components(separatedBy: "\n").count }, [30])
        XCTAssertNil(app.copyFromPanel())
        XCTAssertEqual(copied.count, 2)
        await app.shutdown()
    }

    // MARK: - What ends it

    /// What is there of it goes to the cursor, and nobody has to find out later that it is only a part of the text.
    func testTypeItHereWhileItIsWrittenTellsThatTheRestIsMissing() async throws {
        let app = try await app(hearing: "Type it here")
        try await write(app)
        try await hold(app)
        try await finish(app)
        XCTAssertEqual(hands.performed, ["\(HandCommand.key(KeyChord(parsing: "cmd+v")!))"])
        let lines = try XCTUnwrap(copied.first).components(separatedBy: "\n")
        XCTAssertEqual(lines, (1 ... lines.count).map { "- Thing \($0)" })
        XCTAssertLessThan(lines.count, 30)
        XCTAssertEqual(heard.all, ["\(InstantHands.copiedAsWell) The rest did not come."])
        await app.shutdown()
    }

    /// Wisp had only begun to talk about it, so all of the text is there.
    func testTypeItHereWhileWispTalksAboutItMissesNothing() async throws {
        let app = try await app(hearing: "Type it here")
        (StubAPI.answer, StubAPI.pace) = (["@board text \"To Anna\"\n", "@text \"Friday works.\"\n"] + Array(repeating: "And so on. ", count: 60), 0.3)
        app.ask("Write to Anna")
        try await eventually("it talks about it") { app.drawings.boards.first?.page?.lines.count == 1 && app.phase == .speaking }
        try await hold(app)
        try await eventually("it was typed") { self.hands.performed.count == 1 && app.phase == .idle }
        XCTAssertEqual(hands.performed, ["\(HandCommand.type(text: "Friday works.", into: nil))"])
        XCTAssertNil(app.notice)
        await app.shutdown()
    }

    /// The button does the same. Its answer is the one that was going on, and not the one before.
    func testTheOtherButtonEndsTheAnswerFirst() async throws {
        let app = try await app()
        answer("It is in the File menu.")
        try await ask(app, "Where is Save?")
        try await talking(app)
        app.insertLastAnswer()
        try await eventually("it was typed") { self.hands.performed.count == 1 }
        try await finish(app)
        XCTAssertTrue(try XCTUnwrap(hands.performed.first).contains("First this."), hands.performed.first ?? "")
        XCTAssertNil(app.notice)
        await app.shutdown()
    }
}

