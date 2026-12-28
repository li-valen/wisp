import SwiftUI
import WispCore
import WispDoor
import XCTest
@testable import Wisp

/// The switch under More, behind Claude Code, and the command for Terminal.
@MainActor
final class DoorPanelTests: ShortcutAppCase {
    func testTheSwitchIsOffAndBehindMore() async throws {
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        XCTAssertFalse(texts(in: window).contains(DoorProblem.switchName))
        app.isShowingMore = true
        let folded = texts(in: window)
        XCTAssertTrue(folded.contains(DoorSection.title) && folded.contains("Closed, Off"))
        XCTAssertFalse(folded.contains(DoorProblem.switchName))
        let height = window.frame.height
        app.door.turn(on: true)
        settle(window)
        XCTAssertEqual(window.frame.height, height, "Nothing in the panel moves for it")
        app.door.turn(on: false)
        app.rows.unfolded = [.door]
        let more = texts(in: window)
        XCTAssertTrue(more.contains(DoorProblem.switchName))
        XCTAssertTrue(more.contains("It then sees your screens, clicks and types. Risky steps still ask you."), "Before anybody turns it on")
        XCTAssertFalse(app.door.isOn)
        app.door.turn(on: true)
        let on = texts(in: window)
        XCTAssertTrue(on.contains("Copy the command and run it once in Terminal."))
        XCTAssertTrue(on.contains("Open, On"))
        XCTAssertTrue(on.contains("Looks when you or Claude Code ask.") && !on.contains("Wisp looks only when you ask."), "Else it would not be true")
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// Whoever unlocks the Mac may be somebody else.
    func testALockedMacShowsNothingAndForgetsWhatWasSeen() async throws {
        let app = try app(), address = DoorAddress(folder: FileManager.default.temporaryDirectory.appending(path: "door-\(UUID().uuidString.prefix(8))"))
        defer { try? FileManager.default.removeItem(at: address.folder) }
        let door = Door(at: address), client = DoorClient(at: address)
        door.connect(to: app)
        door.turn(on: true)
        func call(_ wish: DoorWish) async -> DoorAnswer {
            await withCheckedContinuation { waiter in client.call(wish, by: DoorSender(name: "x"), patience: 5) { waiter.resume(returning: $0) } }
        }
        let look = await call(.look)
        XCTAssertFalse(look.hasFailed, look.text)
        let session = NSWorkspace.shared.notificationCenter
        session.post(name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        for wish in [DoorWish.look, .ask("Open Notes"), .steps(["key cmd+n"])] {
            let answer = await call(wish)
            XCTAssertTrue(answer.hasFailed)
            XCTAssertEqual(answer.text, "The Mac is locked.")
        }
        session.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        let steps = await call(.steps(["click 10 10"]))
        XCTAssertTrue(steps.text.contains("Look first."), steps.text)
        door.close()
        await app.shutdown()
    }

    func testTheCommandNamesThisCopyOfWisp() {
        XCTAssertEqual(
            DoorRow.command(for: "/Applications/Wisp.app/Contents/MacOS/Wisp"),
            "claude mcp add --scope user wisp -- /Applications/Wisp.app/Contents/MacOS/Wisp --mcp"
        )
        XCTAssertEqual(
            DoorRow.command(for: "/Users/o'neil/My Apps/Wisp"), "claude mcp add --scope user wisp -- '/Users/o'\\''neil/My Apps/Wisp' --mcp"
        )
    }

    /// Wisp's own Claude Code must not find Wisp among its tools.
    func testWispsOwnClaudeDoesNotKnowTheDoor() {
        let arguments = PlanCommand.arguments(model: ClaudeModel.allCases[0], system: "")
        XCTAssertTrue(arguments.contains("--strict-mcp-config"))
        XCTAssertTrue(arguments.contains("mcp__*"))
    }
}
