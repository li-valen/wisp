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
        XCTAssertEqual(heard.all, ["Okay. Say come back when you want me.", "Here I am."])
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

    /// Without its windows nothing can be seen flying, so nobody waits for that. This one is never shown.
    func testNoFlightIsWaitedFor() async throws {
        let app = try app(NotedHands())
        let overlay = Overlay(state: app)
        XCTAssertEqual(overlay.fly(to: CGPoint(x: 900, y: 500), label: "Save"), 0)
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

    /// A gap in the setup matters more.
    func testAGapInTheSetupIsStillSaid() async throws {
        let app = try app(key: nil)
        app.isHidden = true
        XCTAssertTrue(texts(in: panel(app)).contains("Finish the setup below to start."))
        await app.shutdown()
    }
}

/// Which display the panel opens on.
final class PanelScreenTests: XCTestCase {
    private let laptop = CGRect(x: 0, y: 0, width: 1512, height: 982), beside = CGRect(x: 1512, y: 200, width: 1920, height: 1080)

    func testItIsTheOneWithThePointer() {
        let screens = [laptop, beside]
        XCTAssertEqual(PanelPlace.screen(at: CGPoint(x: 700, y: 500), among: screens), 0)
        XCTAssertEqual(PanelPlace.screen(at: CGPoint(x: 1600, y: 700), among: screens), 1)
        XCTAssertEqual(PanelPlace.screen(at: CGPoint(x: 700, y: 982), among: screens), 0, "The pointer is at the very top, where the menu bar is")
        XCTAssertNil(PanelPlace.screen(at: CGPoint(x: 1600, y: 700), among: [laptop]), "That display is gone")
    }
}
