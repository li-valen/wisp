import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Texts that were closed: asking for one by what it is, and one on several sheets.
@MainActor
final class TextShelfTests: LaTeXTestCase {
    private static let packing = "@board text \"Packing list\"\n@text \"- Tent\"\n", mail = "@board text \"To Anna\"\n@text \"Friday works.\"\n"
    private static let steps = "@board text \"Turn on FileVault\"\n@text \"1. Open Settings\"\n@text \"2. Click it\"\n"

    private func say(_ sentence: String, _ app: AppState) -> OwnAnswer? { app.ownAnswer(to: Sentence(text: sentence)) }
    private func closeAll(_ app: AppState) { app.drawings.boards.map(\.id).forEach(app.drawings.close) }

    private func openAndClose(_ streams: [String], on app: AppState) {
        for stream in streams { open(stream, on: app); closeAll(app) }
    }

    func testAWordOnABoardComesBeforeTheLastText() async throws {
        let app = try app()
        openAndClose([Self.packing, Self.steps, Self.mail], on: app)
        for (sentence, title) in [
            ("Bring back the text", "To Anna"), ("Bring back the draft", "To Anna"), ("Bring back the last reply", "To Anna"),
            ("Bring back the list", "Packing list"), ("Bring back the packing list", "Packing list"), ("Bring back the steps", "Turn on FileVault"),
        ] {
            XCTAssertTrue(app.mayAnswerItself(sentence), sentence)
            XCTAssertEqual(say(sentence, app), .done, sentence)
            XCTAssertEqual(app.drawings.boards.map(\.board.title), [title], sentence)
            closeAll(app)
        }
        await app.shutdown()
    }

    func testAListWithoutTheWordIsFoundByItsPoints() async throws {
        let app = try app()
        openAndClose(["@board text \"Trip\"\n@text \"- Tent\"\n", Self.mail], on: app)
        XCTAssertEqual(say("Bring back the list", app), .done)
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["Trip"])
        await app.shutdown()
    }

    /// "Bring back the text" is also said in an editor.
    func testATextFromAnotherDayIsNotMeant() async throws {
        let app = try app()
        app.shelf.keep(ShelfFixture.entry(Self.mail, age: 90_000))
        for sentence in ["Bring back the text", "Bring back the reply", "Bring back the list"] { XCTAssertNil(say(sentence, app), sentence) }
        await app.shutdown()
    }

    // MARK: On several sheets

    func testATextComesBackWithAllItsSheets() async throws {
        let app = try app()
        open("@board text \"Trip\"\n" + (1 ... 60).map { "@text \"- Thing \($0)\"\n" }.joined(), on: app)
        let before = app.drawings.boards
        app.drawings.boards.reversed().map(\.id).forEach(app.drawings.close)
        XCTAssertEqual(say("Bring back the text", app), .done)
        XCTAssertEqual(app.drawings.boards.map(\.board), before.map(\.board))
        XCTAssertEqual(app.drawings.boards.map(\.paper), before.map(\.paper))
        guard app.drawings.boards.count == 2 else { return XCTFail("both sheets") }
        XCTAssertLessThanOrEqual(app.drawings.boards[0].frame.maxX, app.drawings.boards[1].frame.minX)
        XCTAssertEqual(say("Copy that board", app), .says("Copied."))
        XCTAssertEqual(pasted?.components(separatedBy: "\n").count, 60)
        await app.shutdown()
    }

    func testTheShelfCopiesAllOfAText() async throws {
        let app = try app()
        open("@board text \"Trip\"\n" + (1 ... 60).map { "@text \"- Thing \($0)\"\n" }.joined(), on: app)
        closeAll(app)
        for entry in app.shelf.entries {
            pasteboard.clearContents()
            let problem = await app.export(entry, .copy)
            XCTAssertNil(problem)
            XCTAssertEqual(pasted?.components(separatedBy: "\n").count, 60, entry.title)
        }
        await app.shutdown()
    }

    /// The old second half is still there for whoever wants it, but it is no part of the new text.
    func testTheShelfKnowsWhatDoesNotBelongTogetherAnyMore() async throws {
        let app = try app()
        open("@board text \"Trip\"\n" + (1 ... 60).map { "@text \"- Thing \($0)\"\n" }.joined(), on: app)
        open("@board text \"Trip\"\n@text \"- Tent\"\n", on: app)
        closeAll(app)
        let entry = try XCTUnwrap(app.shelf.entries.first { $0.title == "Trip" })
        let problem = await app.export(entry, .copy)
        XCTAssertNil(problem)
        XCTAssertEqual(pasted, "- Tent")
        await app.shutdown()
    }
}

/// What a file says about the sheets of a text.
final class TextSheetFileTests: XCTestCase {
    func testAFileKnowsWhichSheetItContinues() throws {
        let first = UUID(), second = UUID()
        let entry = ShelfEntry(id: second, title: "Trip (2)", kind: "text", date: .now, lines: ["@board text \"Trip (2)\"", "@text 41 \"- Tent\""], continues: first)
        XCTAssertEqual(try ShelfEntry(json: entry.json(), id: second), entry)
        XCTAssertEqual(entry.pinned(true).dated(.now).continues, first)
        XCTAssertEqual(entry.page?.lines.map(\.number), [41])
        let alone = ShelfEntry(id: first, title: "Trip", kind: "text", date: .now, lines: ["@board text \"Trip\"", "@text 1 \"a\""])
        XCTAssertFalse(String(decoding: try alone.json(), as: UTF8.self).contains("continues"), "files of before stay as they were")
        XCTAssertEqual(ContinuedText.sheets(of: alone, among: [entry, alone]), [alone, entry])
    }

    func testDamagedFilesLeadToNoCircle() {
        let ids = (0 ..< 3).map { _ in UUID() }
        let entries = ids.indices.map { index in
            ShelfEntry(id: ids[index], title: "\(index)", kind: "text", date: .now, lines: ["@board text \"\(index)\""], continues: ids[(index + 1) % 3])
        }
        for entry in entries { XCTAssertEqual(ContinuedText.sheets(of: entry, among: entries).count, 3) }
    }
}
