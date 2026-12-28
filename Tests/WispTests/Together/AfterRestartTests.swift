import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Wisp was started again, and the panel shows the last question with its answer. The text that they are about is closed, and still what "it" means.
@MainActor
final class AfterRestartTests: DiaryTestCase {
    private nonisolated static let reply = "@board text \"To Anna\"\n@text \"Friday works, and I will bring the slides.\"\nIt says yes to Friday."
    private static let words = "Friday works, and I will bring the slides."
    private static let trip = "@board text \"Trip\"\n" + (1 ... 60).map { "@text \"- Thing \($0)\"\n" }.joined() + "Sixty things."

    private func say(_ words: String, _ app: AppState) -> OwnAnswer? { app.ownAnswer(to: Sentence(text: words)) }

    private func restarted(after answer: String = reply) async throws -> AppState {
        let first = try await app(keeps: true)
        script(answer)
        try await ask(first, "Write me a reply to this")
        return try await restart(first)
    }

    func testItIsBroughtBackByWhatPeopleCallIt() async throws {
        let app = try await restarted()
        XCTAssertEqual(app.drawings.boards.count, 0, "nobody asked for it yet")
        for sentence in ["Bring back the reply", "Bring back the text"] {
            XCTAssertEqual(say(sentence, app), .done, sentence)
            XCTAssertEqual(app.drawings.boards.compactMap(\.page?.plainText), [Self.words], sentence)
            app.drawings.boards.map(\.id).forEach(app.drawings.close)
        }
        await app.shutdown()
    }

    /// It opens as well, so that they see what they got.
    func testCopyThatCopiesIt() async throws {
        let app = try await restarted(after: Self.trip)
        XCTAssertEqual(say("Copy that", app), .says("Copied."))
        XCTAssertEqual(copied.last?.components(separatedBy: "\n").count, 60)
        XCTAssertEqual(app.drawings.boards.count, 2)
        await app.shutdown()
    }

    func testClaudeGetsItAndChangesIt() async throws {
        let app = try await restarted()
        let id = try XCTUnwrap(app.shelf.entries.first).id
        script("@text 1 \"Friday works.\"\nIt is shorter now.")
        try await ask(app, "Make it shorter")
        try assertPrompt(has: "@text 1 \"\(Self.words)\"")
        XCTAssertEqual(app.drawings.boards.map(\.id), [id], "the same board")
        XCTAssertEqual(app.drawings.boards.first?.page?.plainText, "Friday works.")
        XCTAssertEqual(app.shelf.entries.map(\.id), [id])
        await app.shutdown()
    }

    func testAChangeFindsItsLineOnTheSecondSheet() async throws {
        let app = try await restarted(after: Self.trip)
        script("@text 60 \"- A kite\"\nThere.")
        try await ask(app, "Change the last one to a kite")
        let sheets = ContinuedText.sheets(of: try XCTUnwrap(app.drawings.boards.first), among: app.drawings.boards)
        XCTAssertEqual(sheets.count, 2)
        XCTAssertEqual(ContinuedText.page(of: sheets).lines.count, 60)
        XCTAssertEqual(ContinuedText.page(of: sheets).lines.last?.content.text, "A kite")
        await app.shutdown()
    }

    /// An answer that writes nothing opens nothing, and from then on "that" is something else.
    func testAnotherQuestionLeavesItClosed() async throws {
        let app = try await restarted()
        script("A form.", "Another one.")
        try await ask(app, "What do these windows on my second display have to do with each other today?")
        XCTAssertEqual(app.drawings.boards.count, 0)
        XCTAssertNil(say("Copy that", app))
        try await ask(app, "Make it shorter")
        try assertPrompt(lacks: "@text")
        await app.shutdown()
    }

    func testNothingIsThereOnceItWasForgotten() async throws {
        let app = try await restarted()
        app.clearHistory()
        XCTAssertNil(say("Copy that", app))
        XCTAssertNil(say("Bring back the reply", app))
        await app.shutdown()
    }
}
