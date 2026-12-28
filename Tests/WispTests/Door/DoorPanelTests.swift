import SwiftUI
import WispCore
import WispDoor
import XCTest
@testable import Wisp

/// The switch under More and the command for Terminal.
@MainActor
final class DoorPanelTests: ShortcutAppCase {
    func testTheSwitchIsOffAndBehindMore() async throws {
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        XCTAssertFalse(texts(in: window).contains(DoorProblem.switchName))
        app.isShowingMore = true
        let more = texts(in: window)
        XCTAssertTrue(more.contains(DoorProblem.switchName))
        XCTAssertTrue(more.contains("It then sees your screens, clicks and types. Risky steps still ask you."), "Before anybody turns it on")
        XCTAssertFalse(app.door.isOn)
        app.door.turn(on: true)
        XCTAssertTrue(texts(in: window).contains("Run this once in Terminal, then start Claude Code again."))
        app.isPanelOpen = false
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
