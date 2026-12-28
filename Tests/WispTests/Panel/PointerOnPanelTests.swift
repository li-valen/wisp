import CoreGraphics
import WispCore
import XCTest
@testable import Wisp

/// The pointer on Wisp's own panel, where it is after every click on the microphone. No picture shows the panel, so there it means nothing:
/// not the board behind it, and not whatever the arrow would stand on in the picture.
@MainActor
final class PointerOnPanelTests: EarlyTestCase {
    private static func board(_ title: String) -> [String] {
        ["@board flow \"\(title)\"\n@node a \"Write\" start\n@node b \"Send\" result\n@edge a b\nLike this.\n"]
    }

    /// The panel is open, and the pointer is in the middle of it.
    private func open(_ app: AppState, over place: CGPoint) {
        mac.pointer = place
        app.drawings.panelFrame = { CGRect(x: place.x - 160, y: place.y - 300, width: 320, height: 600) }
        app.isPanelOpen = true
    }

    private func labels(_ index: Int) throws -> [String] { try sent(index).texts.dropLast() }

    func testAQuestionByClickHasNoPointer() async throws {
        let app = try app(isOn: false)
        open(app, over: CGPoint(x: 700, y: 500))
        app.clickMicrophone()
        try await pass(700)
        app.clickMicrophone()
        try await finish(app)
        XCTAssertEqual(try labels(0), ["The only screen: 1600 x 1039 pixels"])
        await app.shutdown()
    }

    func testATypedQuestionHasNoneEither() async throws {
        let app = try app(isOn: false)
        open(app, over: CGPoint(x: 700, y: 500))
        app.ask("What is this?")
        try await finish(app)
        XCTAssertEqual(try labels(0), ["The only screen: 1600 x 1039 pixels"])
        mac.pointer = CGPoint(x: 100, y: 100)
        app.ask("And this?")
        try await finish(app)
        XCTAssertEqual(try labels(1), ["The only screen, with the mouse pointer on it: 1600 x 1039 pixels"], "Beside the panel it counts")
        await app.shutdown()
    }

    /// Otherwise the early question would be another one, and thrown away each time.
    func testTheEarlyQuestionFollowsTheSameRule() async throws {
        let app = try app()
        open(app, over: CGPoint(x: 700, y: 500))
        app.clickMicrophone()
        try await pass(Self.longHold)
        XCTAssertEqual(StubAPI.questions.count, 1)
        mac.inputs += 1  // macOS counts the click that ends it
        app.clickMicrophone()
        try await finish(app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(app.headStart.record.right, 1)
        XCTAssertEqual(try labels(0), ["The only screen: 1600 x 1039 pixels"])
        await app.shutdown()
    }

    /// "Copy that as LaTeX" and "check my proof" mean the newest board then, and not one that the panel covers.
    func testTheBoardBehindThePanelIsNotMeant() async throws {
        StubAPI.script([Self.board("Mail"), Self.board("Login")])
        let app = try app(isOn: false)
        for question in ["How does mail work?", "And the login?"] {
            app.ask(question)
            try await finish(app)
        }
        let mail = try XCTUnwrap(app.drawings.boards.first { $0.board.title == "Mail" })
        let middle = CGPoint(x: mail.frame.midX, y: mail.frame.midY)
        mac.pointer = middle
        XCTAssertEqual(app.drawings.boardAtPointer?.id, mail.id)
        XCTAssertEqual(app.drawings.subject(of: "What does this mean?", isDrawing: true).board?.board.title, "Mail")
        open(app, over: middle)
        XCTAssertNil(app.drawings.boardAtPointer)
        XCTAssertEqual(app.drawings.subject(of: "What does this mean?", isDrawing: true).board?.board.title, "Login")
        await app.shutdown()
    }
}
