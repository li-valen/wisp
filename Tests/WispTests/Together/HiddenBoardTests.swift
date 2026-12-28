import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// "This page", typed while a board lies where nobody sees it: under the panel, or under the list of questions that has just closed.
@MainActor
final class HiddenBoardTests: DiaryTestCase {
    private func appWithABoardAtThePointer() async throws -> AppState {
        let app = try await app(keeps: true, pages: NotedPages("Page: Shop\n\n# Refunds\nBring the blue slip."))
        script("@board text \"To Anna\"\n@text \"Friday works.\"\nIt says yes.", "You have 30 days.")
        try await ask(app, "Write me a reply to this")
        app.drawings.move(app.drawings.boards[0].id, to: CGPoint(x: 600, y: 400))
        XCTAssertNotNil(app.drawings.boardAtPointer)
        return app
    }

    /// As the field of the panel does it.
    private func type(_ words: String, _ app: AppState) async throws {
        app.typed.text = words
        try await ask(app, try XCTUnwrap(app.typed.take()))
    }

    func testABoardUnderThePanelIsNotMeant() async throws {
        let app = try await appWithABoardAtThePointer()
        app.drawings.panelFrame = { CGRect(x: 560, y: 300, width: 340, height: 600) }
        XCTAssertNil(app.drawings.boardAtPointer)
        try await type("Summarize this page", app)
        try assertPrompt(has: "blue slip")
        await app.shutdown()
    }

    /// The panel is open, and beside the pointer.
    func testABoardBesideThePanelIsMeant() async throws {
        let app = try await appWithABoardAtThePointer()
        app.drawings.panelFrame = { CGRect(x: 1100, y: 300, width: 340, height: 600) }
        try await type("Summarize this page", app)
        try assertPrompt(lacks: "blue slip")
        await app.shutdown()
    }

    func testAQuestionFromTheListIsNotAboutWhatLayUnderIt() async throws {
        let app = try await appWithABoardAtThePointer()
        app.typed.put("Summarize this page")
        try await ask(app, try XCTUnwrap(app.typed.take()))
        try assertPrompt(has: "blue slip")
        await app.shutdown()
    }
}
