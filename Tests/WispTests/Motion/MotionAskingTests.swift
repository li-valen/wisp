import WispCanvas
import WispCore
import WispPlayer
import WispVisuals
import XCTest
@testable import Wisp

/// Asking Claude how a board moves.
@MainActor
final class MotionAskingTests: LaTeXTestCase {
    private static func still(_ title: String) -> String { "@board plot \"\(title)\" -3..3 -2..2\n@put f sin(x) \"f\"\nIt goes up and down.\n" }

    func testTwoBoardsAskOneAfterTheOther() async throws {
        let app = try app()
        app.defaults.set(MotionSetting.automatic.rawValue, forKey: MotionSetting.key)
        app.drawings.motion.reducesMotion = { false }
        open(Self.still("One"), on: app)
        open(Self.still("Two"), on: app)
        let ids = app.drawings.boards.map(\.id)
        XCTAssertEqual(ids.count, 2)
        (StubAPI.answer, StubAPI.pace) = (["@move ", "trace ", "f ", "\"From ", "left ", "to ", "right\""], 0.1)
        app.drawings.playAgain(ids[0])
        try await eventually("asked") { StubAPI.questions.count == 1 }
        app.drawings.playAgain(ids[1])
        try await eventually("second is there") { app.drawings.boards.first { $0.id == ids[1] }?.board.stage?.steps.count == 1 }
        let face = app.drawings.motion.player(for: ids[0])?.rest.face
        XCTAssertNotEqual(face, .asking)
        app.drawings.playAgain(ids[0])
        try await eventually("asked again") { StubAPI.questions.count == 3 }
        XCTAssertEqual(StubAPI.questions.count, 3, "Its button works again")
        await app.shutdown()
    }
}

@MainActor
final class MotionBesideTalkTests: GuideTestCase {
    func testAskingHowABoardMovesCostsNoConversation() async throws {
        try Data(#"{"loggedIn": true, "authMethod": "claude.ai"}"#.utf8).write(to: config.appending(path: "auth.json"))
        try setMode("say", to: "My cat is called Mia.")
        let app = try wisp(via: .plan)
        app.connector.checkPlan()
        await app.connector.finishPlanCheck()
        app.ask("What is your cat called?")
        try await eventually("first", within: 8) { !app.ownConversation.exchanges.isEmpty && app.phase == .idle }
        app.model = .haiku
        _ = app.drawings.begin(question: "", on: TwoDisplays.pictures(), isDrawing: true)
        _ = app.drawings.words(in: "@board plot \"Waves\" -3..3 -2..2\n@put f sin(x) \"f\"\nIt goes up and down.\n") + app.drawings.finish()
        app.drawings.tellTheRest()
        try setMode("say", to: "@move trace f \"From left to right\"")
        app.drawings.playAgain(app.drawings.boards[0].id)
        try await eventually("steps", within: 8) { app.drawings.boards.first?.board.stage?.steps.count == 1 }
        try setMode("say", to: "It is three.")
        app.ask("And how old is it?")
        try await eventually("second", within: 8) { app.ownConversation.exchanges.count == 2 && app.phase == .idle }
        let all = try questions().map { $0.compactMap { $0 as? String }.joined(separator: "\n") }
        XCTAssertTrue(all.dropFirst(2).contains { $0.contains("Mia") }, "Claude was never told what was said before")
        await app.shutdown()
    }
}
