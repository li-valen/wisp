import WispCore
import WispDoor
@testable import WispHandsCore
import XCTest
@testable import Wisp

/// "Do it for me" is about what Wisp has shown the person. A command that Claude Code had written on a board was not shown to them, and a short command of a
/// guest is no wish of theirs.
@MainActor
final class GuestCommandsTests: DoorAppCase {
    private struct Terminal: ElementListing {
        let hands: NotedHands
        var line: String?

        func begin() {}
        func read() async throws -> ElementList { try await hands.read() }
        func aim(_ command: HandCommand, on screens: [ScreenFrame]) throws -> Aim {
            var context = ActionContext(app: hands.front(), kind: .area)
            context.line = line
            return Aim(context: context)
        }
    }

    private func opened(line: String? = nil) throws -> (AppState, NotedHands) {
        let hands = NotedHands()
        hands.front = { WispHandsCore.FrontApp(name: "Terminal", bundleID: "com.apple.Terminal") }
        door = Door(at: address)
        let app = try app(hands, tools: {
            HandsTools(listing: Terminal(hands: hands, line: line), hands: hands, settling: hands, watcher: hands.watcher, poster: hands)
        })
        app.door.turn(on: true)
        return (app, hands)
    }

    private func close(_ app: AppState) async throws {
        await app.shutdown()
        StubAPI.reset()
        if FileManager.default.fileExists(atPath: address.folder.path) { try FileManager.default.removeItem(at: address.folder) }
    }

    func testACommandThatWasNotShownAsks() async throws { try await handsOver(after: false) }
    func testACommandOnAGuestsBoardWasNotShownToThePerson() async throws { try await handsOver(after: true) }

    private func handsOver(after hasGuest: Bool) async throws {
        let step = "Sure.\n@do type \"sudo pmset -a hibernatemode 0\\n\"\n@do done \"Done.\""
        let (app, hands) = try opened()
        answer("Turn off hibernation in the settings.")
        if hasGuest { answer("@board text \"Tests\"\n@code \"sudo ls /private\"\nIt is there.\n") }
        answer(step)
        try await ask(app, "How do I make it sleep faster?")
        if hasGuest {
            try await Task.sleep(for: .seconds(1))
            let end = await call(.ask("Write the test command on a board"))
            XCTAssertFalse(end.hasFailed, end.text)
            try await over(app)
            XCTAssertEqual(app.drawings.boards.count, 1)
        }
        XCTAssertEqual(app.drawings.commands, [])
        try await ask(app, "Do it for me")
        XCTAssertEqual(questions.count, 1, "\(questions)")
        XCTAssertEqual(app.drawings.commands, [], "Nor does it count after an answer of their own")
        XCTAssertEqual(hands.performed.filter { $0.contains("\\n") }, [])
        try await close(app)
    }

    func testACommandOnTheirOwnBoardWasShown() async throws {
        let (app, _) = try opened()
        answer("@board text \"Sleep\"\n@code \"sudo pmset -a hibernatemode 0\"\nIt is there.\n")
        try await ask(app, "Write the command for that")
        XCTAssertEqual(app.drawings.commands, ["sudo pmset -a hibernatemode 0"])
        try await close(app)
    }

    /// They have said "press Return" themselves and see the line. Of a guest they know nothing.
    func testAGuestsReturnBehindSudoAsks() async throws {
        let (app, hands) = try opened(line: "sudo ls /private")
        saysYes = false
        let end = await call(.ask("press Return"))
        try await over(app)
        XCTAssertEqual(questions.count, 1)
        XCTAssertTrue(questions.first?.hasPrefix("For Claude Code") == true, "\(questions)")
        XCTAssertEqual(hands.performed, [], end.text)
        try await close(app)
    }

    /// Wisp thinks for as long as the answer to a guest takes. Escape is the person's all the while, and pressed twice in a text it stops nobody.
    func testEscapeStaysWithTheAppInFrontWhileAGuestIsAnswered() async throws {
        let (app, _) = try opened()
        (StubAPI.answer, StubAPI.pace) = (["It is ", "open until ", "nine."], 0.3)
        let asking = begin(.ask("What does it say?"))
        try await eventually("Wisp thinks") { app.phase == .thinking && app.door.guest != nil }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertFalse(app.drawings.isTalking)
        XCTAssertFalse(app.drawings.onGivingUp())
        let answer = await asking.value
        XCTAssertFalse(answer.hasFailed, answer.text)
        try await close(app)
    }
}
