import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// What a question brings along while a text is open.
@MainActor
final class TextNoteTests: LaTeXTestCase {
    private static let essay = "@board text \"Essay\"\n" + (1 ... 12).map {
        "@text \"Paragraph \($0) says it once more. A linear map lets you split the sum, so each vector goes on its own and lands on zero. Two zeros add up to zero, and a multiple of zero is zero, which is all that a subspace asks for.\"\n"
    }.joined()
    private static let weather = "What is the weather in Lisbon like today and tomorrow"

    private func note(_ question: String, _ app: AppState, circled: [OpenBoard.ID] = []) -> String {
        app.drawings.subject(of: question, isDrawing: true, circled: circled).note ?? ""
    }

    func testAnotherQuestionDoesNotBringAllOfAnOldTextAlong() async throws {
        let app = try app()
        open(Self.essay, on: app)
        XCTAssertTrue(note("Rewrite all of the paragraphs so that a landlord would like them", app).contains("Paragraph 12"), "it was just written")
        open("It is sunny.", on: app)
        let brief = note(Self.weather, app)
        XCTAssertTrue(brief.contains("Essay"), brief)
        XCTAssertFalse(brief.contains("Paragraph 5"), brief)
        XCTAssertLessThan(brief.count, 900)
        for question in ["Make it shorter", "Is the essay too long for a person who has never heard of any of this?"] {
            XCTAssertTrue(note(question, app).contains("Paragraph 12"), question)
        }
        let board = app.drawings.boards[0]
        XCTAssertTrue(note(Self.weather, app, circled: [board.id]).contains("Paragraph 12"), "circled")
        pointer = CGPoint(x: board.frame.midX, y: board.frame.midY)
        XCTAssertTrue(note(Self.weather, app).contains("Paragraph 12"), "pointed at")
        await app.shutdown()
    }

    func testClaudeGetsOneTextAndNotItsSheets() async throws {
        let app = try app()
        open(Self.flow, on: app)
        open("@board text \"Trip\"\n" + (1 ... 60).map { "@text \"- Thing \($0)\"\n" }.joined(), on: app)
        let note = note("Type it here", app)
        XCTAssertEqual(note.components(separatedBy: "@board").count, 3, "the text, and how to change another board: \(note)")
        for number in 1 ... 60 { XCTAssertTrue(note.contains("@text \(number) \"- Thing \(number)\""), "\(number)") }
        XCTAssertTrue(note.contains("Also open: \"Login\"."), note)
        await app.shutdown()
    }

    /// The last answer changed the first sheet, and the second one is the newest board.
    func testATextThatWasJustChangedGoesAlongWhole() async throws {
        let app = try app()
        open("@board text \"Trip\"\n" + (1 ... 60).map { "@text \"- Thing number \($0) of many\"\n" }.joined(), on: app)
        open("@text 3 \"- Tea\"\nDone.", on: app)
        let note = note("Rewrite all of the points so that a landlord would like them", app)
        XCTAssertTrue(note.contains("Thing number 60"), note)
        await app.shutdown()
    }

    func testWithDrawingOffBothSheetsOfTheTextStay() async throws {
        let app = try app()
        open("@board text \"Trip\"\n" + (1 ... 60).map { "@text \"- Thing \($0)\"\n" }.joined(), on: app)
        XCTAssertEqual(app.drawings.subject(of: "Is this trip too long?", isDrawing: false).staying.count, 2)
        await app.shutdown()
    }

    /// Every question pays for it, and the early one does so a second time.
    func testAnOpenTextCostsAnotherQuestionNothing() async throws {
        let app = try app()
        open(Self.essay, on: app)
        open("It is sunny.", on: app)
        let count = 50
        let brief = ContinuousClock().measure { for _ in 0 ..< count { _ = note(Self.weather, app) } } / count
        let whole = ContinuousClock().measure { for _ in 0 ..< count { _ = note("Make it shorter", app) } } / count
        print("Note of an open essay: \(brief) for another question, \(whole) for one about it")
        XCTAssertLessThan(brief, .microseconds(600), "in a debug build")
        await app.shutdown()
    }
}
