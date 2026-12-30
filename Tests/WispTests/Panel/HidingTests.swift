import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// "Hide yourself" and "come back". Only the companion goes: everything that an answer draws and does still comes.
@MainActor
final class HidingTests: HandsTestCase {
    func testItGoesAndComesBackWithoutClaude() async throws {
        let app = try app(NotedHands())
        app.ask("Hide yourself")
        XCTAssertTrue(app.isHidden, "At once, and not after the words")
        try await finish(app)
        app.ask("Come back")
        XCTAssertFalse(app.isHidden)
        try await finish(app)
        XCTAssertEqual(heard.all, ["Okay. Say “come back” when you want me.", "Here I am."])
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testBothWorkByVoice() async throws {
        let app = try app(NotedHands(), hearing: SpokenScript(timedWords: [.init("Hide", 60...180), .init("yourself", 190...400)]))
        app.beginListening()
        try await Task.sleep(for: .milliseconds(700))
        app.finishListening()
        try await eventually("it is hidden") { app.isHidden }
        try await finish(app)
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    /// "Come back" can mean many things as long as Wisp is there.
    func testComeBackIsAQuestionWhileItIsThere() async throws {
        let app = try app(NotedHands())
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Come back")))
        XCTAssertFalse(app.mayAnswerItself("where are you"))
        app.isHidden = true
        XCTAssertTrue(app.mayAnswerItself("where are you"))
        XCTAssertTrue(app.mayAnswerItself("hide"))
        await app.shutdown()
    }

    func testMarksBoardsAndStepsStillCome() async throws {
        let hands = NotedHands()
        let app = try app(hands)
        app.isHidden = true
        answer("Here.\n@circle 100 100 80 40 \"Here\"\n@board flow \"Mail\"\n@node a \"Write\" start\n", "@do key a\n@do done \"Typed.\"")
        try await ask(app, "Where is it?")
        XCTAssertTrue(app.drawings.screens.hasMarks)
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["Mail"])
        XCTAssertEqual(heard.all, ["Here."])
        try await ask(app, "Type an a")
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertTrue(app.isHidden)
        await app.shutdown()
    }

    /// By its words and by a click, and each time only once.
    func testTheCompanionItselfIsTold() async throws {
        let app = try app(NotedHands()), companion = NotedCompanion()
        app.overlay = companion
        app.ask("Hide yourself")
        try await finish(app)
        XCTAssertEqual(companion.calls, ["hide"])
        app.ask("Come back")
        try await finish(app)
        XCTAssertEqual(companion.calls, ["hide", "show"])
        app.showCompanion(false)
        app.showCompanion()
        XCTAssertEqual(companion.calls, ["hide", "show", "hide", "show"])
        await app.shutdown()
    }

    /// The slip beside the companion is where a failure stands, and the panel is closed.
    func testWhatWentWrongIsSaidAloudMeanwhile() async throws {
        let app = try app(NotedHands())
        app.fail("The connection was lost.")
        XCTAssertEqual(heard.all, [])
        app.isHidden = true
        app.fail("The connection was lost.")
        XCTAssertEqual(heard.all, ["The connection was lost."])
        await app.shutdown()
    }
}

/// The same in the panel.
@MainActor
final class HidingPanelTests: ShortcutAppCase {
    func testThePanelSaysItAndBringsItBack() async throws {
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        XCTAssertFalse(texts(in: window).contains("Come back"))
        app.isHidden = true
        let hidden = texts(in: window)
        XCTAssertTrue(hidden.contains("Come back"))
        XCTAssertTrue(hidden.contains("Wisp is hidden."))
        app.isHidden = false
        XCTAssertFalse(texts(in: window).contains("Come back"))
        app.isShowingMore = true
        XCTAssertTrue(texts(in: window).contains("Show Wisp beside the pointer"))
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// "Say come back when you want me" is not true any more once it is back, and "Here I am" not once it is gone.
    func testAClickTakesBackWhatWispSaidAboutIt() async throws {
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        func shown(after words: String) async throws -> [String] {
            app.ask(words)
            try await eventually("it was said") { app.notice != nil && app.phase == .idle }
            try await rest(window)
            return texts(in: window)
        }
        let hidden = try await shown(after: "Hide yourself")
        XCTAssertTrue(hidden.contains("Okay. Say “come back” when you want me."), "\(hidden.prefix(8))")
        XCTAssertTrue(hidden.contains("Come back"), "\(hidden.prefix(8))")
        app.showCompanion()
        XCTAssertFalse(texts(in: window).contains { $0.contains("come back") })
        _ = try await shown(after: "Hide yourself")
        let back = try await shown(after: "Come back")
        XCTAssertTrue(back.contains("Here I am."))
        app.showCompanion(false)
        XCTAssertFalse(texts(in: window).contains("Here I am."))
        app.showCompanion()
        app.notice = "Copied."
        app.showCompanion(false)
        XCTAssertTrue(texts(in: window).contains("Copied."), "That is as true as before")
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// A gap in the setup matters more.
    func testAGapInTheSetupIsStillSaid() async throws {
        let app = try app(key: nil)
        await app.connector.finishKeyCheck()
        app.isHidden = true
        XCTAssertTrue(texts(in: panel(app)).contains("Finish the setup below to start."))
        await app.shutdown()
    }
}

/// Notes what it is told, and shows nothing.
@MainActor
final class NotedCompanion: Companion {
    private(set) var calls: [String] = []
    /// How long it takes to a mark, in seconds.
    var flight = 0.0
    var drawn: Int { calls.count { $0 == "draw" } }

    /// How much was told before each time that it was called home.
    private(set) var homes: [Int] = []

    func forget() { (calls, homes) = ([], []) }
    func show() { calls += ["show"] }
    func hide() { calls += ["hide"] }
    func fly(to target: CGPoint, label: String, tint: MarkTint, within limit: Double) -> Double {
        calls += ["fly to \(label)"]
        return 0
    }
    func visit(_ target: CGPoint, label: String) { calls += ["visit \(label)"] }
    func draw(_ job: PenJob) -> Double {
        calls += ["draw"]
        return flight
    }
    func setOut(for job: PenJob) { calls += ["set out"] }
    func hurry(within limit: Double) {}
    func returnHome() { homes += [calls.count] }
}
