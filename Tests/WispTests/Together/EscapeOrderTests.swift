import Combine
import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// One press of Escape does one thing. `Drawings.escape` says in which order.
@MainActor
final class EscapeOrderTests: TogetherTestCase {
    private var talk: [String] { ["First this. "] + Array(repeating: "Then that. ", count: 200) }

    /// Presses that are meant one after the other, and not a double one.
    private func press(_ app: AppState, over board: OpenBoard.ID? = nil) { _ = app.drawings.escape(over: board, after: SilencingEsc()) }

    /// The list, the voice, a board, the marks of the last answer, and then what was kept.
    func testAllOfItAtOnce() async throws {
        let app = try await wisp()
        let door = DiaryDoor(state: app, onOpen: { _ in }, onClose: {}, onAsk: {})
        answer("@circle 300 300 80 40 \"Old\"\nHere.\n")
        try await ask(app, "Where was it?")
        try await ask(app, "Keep that there")
        StubAPI.script([[Self.ring + Self.text] + talk])
        StubAPI.pace = 0.05
        app.ask("Write to Anna, and where is Share?")
        try await eventually("it talks") { self.heard.all.contains("It is up here.") }
        door.open()
        func state() -> [String] {
            [door.model == nil ? "" : "list", app.phase == .idle ? "" : "voice", app.drawings.boards.isEmpty ? "" : "board"].filter { !$0.isEmpty } + marks(app)
        }
        XCTAssertEqual(state(), ["list", "voice", "board", "Old", "Share"])
        press(app)
        XCTAssertEqual(state(), ["voice", "board", "Old", "Share"])
        press(app)
        XCTAssertEqual(state(), ["board", "Old"], "Silenced, and the marks of that answer go with it")
        press(app)
        XCTAssertEqual(state(), ["Old"])
        press(app)
        XCTAssertEqual(state(), [])
        press(app)
        await app.shutdown()
    }

    /// Once the voice is done by itself, its marks are a step of their own, before those that were kept.
    func testTheNewestMarksGoFirst() async throws {
        let app = try await wisp()
        answer("@circle 300 300 80 40 \"Old\"\nHere.\n", Self.ring)
        try await ask(app, "Where was it?")
        try await ask(app, "Keep that there")
        try await ask(app, "Where is Share?")
        XCTAssertEqual(marks(app), ["Old", "Share"])
        press(app)
        XCTAssertEqual(marks(app), ["Old"])
        press(app)
        XCTAssertEqual(marks(app), [])
        await app.shutdown()
    }

    /// A double press while Wisp talks means the voice, as it means the task while one runs.
    func testASecondPressRightAfterwardsTakesNoMark() async throws {
        let app = try await wisp()
        answer("@circle 300 300 80 40 \"Old\"\nHere.\n")
        try await ask(app, "Where was it?")
        try await ask(app, "Keep that there")
        StubAPI.script([talk])
        StubAPI.pace = 0.05
        app.ask("And then?")
        try await eventually("it talks") { self.heard.all.contains("First this.") }
        let next = app.drawings.escape(over: nil, after: SilencingEsc())
        XCTAssertEqual(app.phase, .idle)
        _ = app.drawings.escape(over: nil, after: next)
        XCTAssertEqual(marks(app), ["Old"])
        await app.shutdown()
    }

    /// Whoever wants a task to stop often presses it three or four times.
    func testAThirdPressThatStoppedATaskClosesNothing() async throws {
        let hands = NotedHands()
        hands.slows = { _ in .seconds(3) }
        let app = try await wisp(hands)
        answer(Self.text, "@do key a\n")
        try await ask(app, "Write to Anna")
        app.ask("Type")
        try await eventually("it types") { !hands.performed.isEmpty }
        hands.watcher.onStop?(.escape)
        try await eventually("it has stopped") { !app.isActing && app.phase == .idle }
        XCTAssertTrue(app.drawings.isStoppedByEscape)
        var esc = SilencingEsc(stoppedAt: .now)  // as `DrawingWindows` has it then
        for _ in 0 ..< 3 { esc = app.drawings.escape(over: nil, after: esc) }
        XCTAssertEqual(app.drawings.boards.count, 1)
        let start = ContinuousClock.now, stopped = SilencingEsc(stoppedAt: start)
        XCTAssertFalse(stopped.pressed(hasSilenced: false, at: start + .milliseconds(900)).closes)
        XCTAssertTrue(stopped.pressed(hasSilenced: false, at: start + .milliseconds(1100)).closes, "Later it is meant for the board again")
        answer("@do key b\n@do done \"It is there.\"")
        hands.slows = { _ in .zero }
        try await ask(app, "Make a new one")
        XCTAssertFalse(app.drawings.isStoppedByEscape)
        await app.shutdown()
    }

    /// Whoever wants quiet wants it from all of it, and the finished picture stays for the next press.
    func testWhatMovesEndsWithTheVoiceAndBeforeItsBoard() async throws {
        let app = try await wisp()
        app.drawings.motion.reducesMotion = { false }
        answer("@board plane \"A shear\"\n@matrix 1 1 0 1\nIt leans.\n")
        try await ask(app, "What does it do?")
        let id = app.drawings.boards[0].id
        app.drawings.playAgain(id)
        XCTAssertTrue(app.drawings.motion.isOpen)
        press(app, over: id)
        XCTAssertFalse(app.drawings.motion.isOpen)
        XCTAssertEqual(app.drawings.boards.map(\.isAtRest), [true])
        press(app, over: id)
        XCTAssertEqual(app.drawings.boards.count, 0)
        await app.shutdown()
    }

    /// The board under the pointer goes also if it is pinned, and a pinned one elsewhere never does.
    func testAPinnedBoardOnlyGoesUnderThePointer() async throws {
        let app = try await wisp()
        answer(Self.ring + Self.text)
        try await ask(app, "Write to Anna, and where is Share?")
        let id = app.drawings.boards[0].id
        app.drawings.togglePin(id)
        press(app)
        XCTAssertEqual([app.drawings.boards.count, marks(app).count], [1, 0])
        press(app, over: id)
        XCTAssertEqual(app.drawings.boards.count, 0)
        await app.shutdown()
    }

    // MARK: - While Wisp thinks

    /// It has understood something else, which the slip has just shown. Until the first step nobody listens for a stop, and the boards got both presses.
    func testTwoPressesEndAQuestionThatIsStillThoughtAbout() async throws {
        let app = try await wisp()
        answer("@board flow \"One\"\n@node a \"Here\" start\nThis is one.\n@board flow \"Two\"\n@node b \"There\" start\nAnd this is the other.\n")
        try await ask(app, "Which ways are there?")
        XCTAssertEqual(app.drawings.boards.count, 2)
        (StubAPI.answer, StubAPI.pace) = (["Sure.\n\(StepMark.ofThisLaunch.text) type \"Milk\"\n"], 0.8)
        app.ask("Put milk on my list")
        try await eventually("the key is taken") { app.drawings.isTalking }
        XCTAssertEqual(app.phase, .thinking)
        let next = app.drawings.escape(over: nil, after: SilencingEsc())
        XCTAssertEqual(app.drawings.boards.count, 1, "The first one does what it always does")
        try await Task.sleep(for: .milliseconds(150))
        let last = app.drawings.escape(over: nil, after: next)
        XCTAssertEqual(app.phase, .idle)
        XCTAssertEqual(app.notice, "Stopped.")
        _ = app.drawings.escape(over: nil, after: last)
        XCTAssertEqual(app.drawings.boards.count, 1, "And whoever hits the key once more loses nothing")
        XCTAssertFalse(last.pressed(hasSilenced: false, at: .now + .milliseconds(700)).closes, "also a moment later, as after a task")
        try await Task.sleep(for: .milliseconds(1_000))
        XCTAssertEqual([app.isActing, app.speaker.isSpeaking], [false, false])
        try await eventually("the key is given back") { !app.drawings.isTalking }
        await app.shutdown()
    }

    /// A text waits a moment for the rest of it before it opens. Nobody has seen anything of it by then.
    func testATextThatIsStillToOpenDoesNotComeUpWithTheStop() async throws {
        let app = try await wisp()
        (StubAPI.answer, StubAPI.pace) = (["I said yes.\n"], 0.8)
        app.ask("What should I answer?")
        try await eventually("Claude thinks about it") { StubAPI.questions.count == 1 }
        _ = app.drawings.words(in: "@board text \"To Anna\"\n@text \"Hi Anna,\"\n")
        XCTAssertNotNil(app.drawings.answer.textSince)
        XCTAssertEqual(app.phase, .thinking)
        var esc = SilencingEsc()
        for _ in 1 ... 2 { esc = app.drawings.escape(over: nil, after: esc) }
        XCTAssertEqual(app.phase, .idle)
        try await Task.sleep(for: .milliseconds(900))
        XCTAssertEqual(app.drawings.boards.count, 0)
        await app.shutdown()
    }

    // MARK: - The panel

    /// The panel has the keyboard, so it comes before all of them: a talk first, then the panel, and nothing on the screen.
    func testInThePanelItDropsTheTalkAndThenClosesThePanel() async throws {
        let app = try await wisp()
        answer(Self.ring + Self.text)
        try await ask(app, "Write to Anna, and where is Share?")
        var isClosed = false
        app.openPanel {}
        app.clickMicrophone()
        XCTAssertTrue(app.isTalking)
        app.leavePanel { isClosed = true }
        XCTAssertFalse(app.isTalking)
        XCTAssertFalse(isClosed)
        app.leavePanel { isClosed = true }
        XCTAssertTrue(isClosed)
        XCTAssertEqual(app.drawings.boards.count, 1)
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// While one has the keyboard the other has not: the list closes the panel, and a question from it opens it again, with the cursor in its field.
    func testThePanelAndTheListGiveEachOtherTheKeyboard() async throws {
        let app = try await wisp()
        answer("Up here.")
        try await ask(app, "Where is Save?")
        var log: [String] = []
        let door = DiaryDoor(state: app, onOpen: { _ in
            log += ["list"]
            app.isPanelOpen = false  // as `StatusItem.hidePanel` does
        }, onClose: { log += ["list closed"] }, onAsk: { app.openPanel { log += ["panel"] } })
        app.openPanel { log += ["panel"] }
        app.clickMicrophone()
        let calls = app.typed.calls
        app.diary.onShow?()
        XCTAssertFalse(app.isTalking, "Nobody could see that the microphone is on")
        XCTAssertEqual(app.typed.calls, calls, "The cursor is in the search field")
        door.model?.ask(app.diary.book.entries[0])
        XCTAssertEqual(log, ["panel", "list", "list closed", "panel"])
        XCTAssertEqual(app.typed.calls, calls + 1)
        XCTAssertEqual(app.typed.text, "Where is Save?")
        XCTAssertTrue(app.isPanelOpen)
        app.isPanelOpen = false
        await app.shutdown()
    }
}
