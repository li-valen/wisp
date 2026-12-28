import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// A text on more than one sheet is still one text: changed, made longer or shorter, and none of it gets lost or stays behind.
@MainActor
final class TextSheetsTests: LaTeXTestCase {
    private func say(_ sentence: String, _ app: AppState, board: OpenBoard? = nil) -> OwnAnswer? {
        app.ownAnswer(to: Sentence(text: sentence, board: board))
    }

    private func texts(_ board: OpenBoard) -> [String] { board.board.page?.lines.map(\.content.text) ?? [] }
    private func all(_ app: AppState) -> [String] { app.drawings.boards.flatMap(texts) }
    private func titles(_ app: AppState) -> [String] { app.drawings.boards.map(\.board.title) }
    private func things(_ numbers: ClosedRange<Int>) -> [String] { numbers.map { "Thing \($0)" } }
    private func list(_ count: Int, _ title: String = "Trip") -> String {
        "@board text \"\(title)\"\n" + (1 ... count).map { "@text \"- Thing \($0)\"\n" }.joined()
    }

    /// The sizes of type on the open boards.
    private func type(_ app: AppState) -> [CGFloat] { app.drawings.boards.map { if case let .sheet(.text(page)) = $0.laidOut { page.em } else { 0 } } }

    private func assertReadable(_ app: AppState, line: UInt = #line) {
        XCTAssertTrue(type(app).allSatisfy { $0 >= 11 }, "\(type(app))", line: line)
        for board in app.drawings.boards { XCTAssertNotEqual(board.board.page?.lines.last?.content.kind, .heading, line: line) }
    }

    @discardableResult
    private func answer(_ stream: String, to question: String, on app: AppState) -> String {
        let note = app.drawings.begin(question: question, on: TwoDisplays.pictures(), isDrawing: true)
        _ = app.drawings.words(in: stream) + app.drawings.finish()
        return note ?? ""
    }

    private func point(at board: OpenBoard) { pointer = CGPoint(x: board.frame.midX, y: board.frame.midY) }

    // MARK: Written again

    func testAShorterVersionTakesTheOldSecondSheetAway() async throws {
        let app = try app()
        open(list(60), on: app)
        XCTAssertEqual(titles(app), ["Trip", "Trip (2)"])
        answer("@board text \"Trip\"\n@text \"- Tent\"\n@text \"- Food\"\nShorter now.", to: "Make it shorter", on: app)
        XCTAssertEqual(all(app), ["Tent", "Food"])
        XCTAssertEqual(say("Copy that", app), .says("Copied."))
        XCTAssertEqual(pasted, "- Tent\n- Food")
        let note = answer("Sure.", to: "Type it here", on: app)
        XCTAssertTrue(note.contains("Tent"), note)
        XCTAssertFalse(note.contains("Thing"), note)
        await app.shutdown()
    }

    func testAVersionOfTheSameLengthUsesTheSameSheets() async throws {
        let app = try app()
        open(list(60), on: app)
        let before = app.drawings.boards
        answer(list(58).replacing("Thing", with: "Better thing"), to: "Make it better", on: app)
        XCTAssertEqual(app.drawings.boards.map(\.id), before.map(\.id))
        XCTAssertEqual(app.drawings.boards.map(\.frame), before.map(\.frame), "nothing moved")
        XCTAssertEqual(all(app), (1 ... 58).map { "Better thing \($0)" })
        await app.shutdown()
    }

    /// "Reply to Anna (2)" can also be what Claude calls another version.
    func testASecondVersionIsNoSecondHalf() async throws {
        let app = try app()
        open("@board text \"Reply to Anna\"\n@text \"First version.\"", on: app)
        open("@board text \"Reply to Anna (2)\"\n@text \"Second version.\"", on: app)
        XCTAssertEqual(say("Copy that", app), .says("Copied."))
        XCTAssertEqual(pasted, "Second version.")
        let note = answer("Sure.", to: "Type it here", on: app)
        XCTAssertFalse(note.contains("First version."), note)
        XCTAssertTrue(note.contains("Also open: \"Reply to Anna\""), note)
        await app.shutdown()
    }

    func testALongTextNeverWritesOverAnotherBoardWithTheNextTitle() async throws {
        let app = try app()
        open("@board text \"Trip (2)\"\n@text \"The other trip.\"", on: app)
        open(list(50), on: app)
        XCTAssertEqual(app.drawings.boards.count, 3)
        XCTAssertEqual(Set(titles(app)).count, 3, "\(titles(app))")
        XCTAssertEqual(texts(app.drawings.boards[0]), ["The other trip."])
        XCTAssertEqual(say("Copy that", app), .says("Copied."))
        XCTAssertEqual(pasted?.components(separatedBy: "\n"), things(1 ... 50).map { "- " + $0 })
        await app.shutdown()
    }

    func testAPinnedSecondSheetStaysButIsNoPartAnyMore() async throws {
        let app = try app()
        open(list(60), on: app)
        app.drawings.togglePin(app.drawings.boards[1].id)
        answer("@board text \"Trip\"\n@text \"- Tent\"\n", to: "Make it shorter", on: app)
        XCTAssertEqual(all(app), ["Tent"] + things(41 ... 60))
        XCTAssertEqual(say("Copy that", app), .says("Copied."))
        XCTAssertEqual(pasted, "- Tent")
        await app.shutdown()
    }

    func testAnAnswerThatIsTakenBackBringsBothSheetsBack() async throws {
        let app = try app()
        open(list(60), on: app)
        let before = app.drawings.boards
        _ = app.drawings.begin(question: "Make it shorter", on: TwoDisplays.pictures(), isDrawing: true)
        _ = app.drawings.words(in: "@board text \"Trip\"\n@text \"- Tent\"\n")
        XCTAssertEqual(all(app), ["Tent"])
        app.drawings.withdraw()
        XCTAssertEqual(app.drawings.boards, before)
        XCTAssertEqual(say("Copy that board", app), .says("Copied."))
        XCTAssertEqual(pasted?.components(separatedBy: "\n").count, 60)
        await app.shutdown()
    }

    // MARK: Made longer

    func testALineThatIsAddedToTheFirstSheetGoesToTheEnd() async throws {
        let app = try app()
        open(list(60), on: app)
        point(at: app.drawings.boards[0])
        let note = answer("@text \"- Milk\"\nAdded.", to: "Add milk to this", on: app)
        XCTAssertTrue(note.contains("- Thing 60"), note)
        XCTAssertEqual(titles(app), ["Trip", "Trip (2)"])
        XCTAssertEqual(all(app), things(1 ... 60) + ["Milk"])
        await app.shutdown()
    }

    func testMoreSheetsThanBoardsUsuallyStay() async throws {
        let app = try app()
        open("@clear\n" + (1 ... 170).reduce("@board text \"Trip\"\n") { $0 + "@text \"- Thing \($1)\"\n" }, on: app)
        XCTAssertEqual(all(app), things(1 ... 170))
        XCTAssertEqual(say("Copy that", app), .says("Copied."))
        XCTAssertEqual(pasted?.components(separatedBy: "\n").count, 170)
        assertReadable(app)
        await app.shutdown()
    }

    // MARK: Lines with a number

    func testNewLinesWithANumberGoOnOnTheNextSheet() async throws {
        let app = try app()
        open(list(40), on: app)
        answer("@text 41 \"- Milk\"\n@text 42 \"- Bread\"\n@text 43 \"- Eggs\"\nAdded.", to: "Add milk, bread and eggs", on: app)
        XCTAssertEqual(all(app), things(1 ... 40) + ["Milk", "Bread", "Eggs"])
        XCTAssertEqual(titles(app), ["Trip", "Trip (2)"])
        assertReadable(app)
        await app.shutdown()
    }

    func testAWholeTextWithNumbersLosesNothing() async throws {
        for start in ["@board text \"Trip\"\n", ""] {
            let app = try app()
            open(list(3), on: app)
            answer(start + (1 ... 70).map { "@text \($0) \"- Better thing \($0)\"\n" }.joined(), to: "Make it longer", on: app)
            XCTAssertEqual(all(app), (1 ... 70).map { "Better thing \($0)" })
            assertReadable(app)
            XCTAssertEqual(say("Copy that", app), .says("Copied."))
            XCTAssertEqual(pasted?.components(separatedBy: "\n").count, 70)
            await app.shutdown()
        }
    }

    func testALineThatGetsLongPushesTheLastOnesOn() async throws {
        let app = try app()
        open(list(38), on: app)
        let long = String(repeating: "a few more words ", count: 40).trimmingCharacters(in: .whitespaces)
        answer("@text 3 \"- \(long)\"\n@text 4 \"- \(long)\"\nDone.", to: "Say more about thing 3 and 4", on: app)
        XCTAssertEqual(all(app), things(1 ... 2) + [long, long] + things(5 ... 38))
        XCTAssertEqual(titles(app), ["Trip", "Trip (2)"])
        assertReadable(app)
        await app.shutdown()
    }

    /// It is one text, so a number means one line, whichever sheet that is on.
    func testANumberFindsItsLineOnAnySheet() async throws {
        let app = try app()
        open(list(60), on: app)
        let note = answer("@text 50 \"- Milk\"\n@text 2 \"- Bread\"\n@text \"- Eggs\"\n", to: "Change this", on: app)
        XCTAssertTrue(note.contains("@text 50 \"- Thing 50\""), note)
        XCTAssertEqual(all(app), ["Thing 1", "Bread"] + things(3 ... 49) + ["Milk"] + things(51 ... 60) + ["Eggs"])
        let ids = app.drawings.boards.map(\.id)
        answer("@focus 50\n", to: "Where is the milk on this?", on: app)
        XCTAssertEqual(app.drawings.boards.map(\.board.math.focusedID), [nil, "50"])
        XCTAssertEqual(app.drawings.boards.map(\.id), ids)
        await app.shutdown()
    }

    func testASheetThatGetsEmptyGoes() async throws {
        let app = try app()
        open(list(45), on: app)
        answer((41 ... 45).map { "@text \($0) \"\"\n" }.joined(), to: "Remove the last five", on: app)
        XCTAssertEqual(titles(app), ["Trip"])
        XCTAssertEqual(all(app), things(1 ... 40))
        await app.shutdown()
        let other = try self.app()
        open(list(45), on: other)
        answer((1 ... 40).map { "@text \($0) \"\"\n" }.joined(), to: "Remove the first forty", on: other)
        XCTAssertEqual(titles(other), ["Trip"])
        XCTAssertEqual(all(other), things(41 ... 45))
        await other.shutdown()
    }

    func testAHeadingGoesOnWithItsParagraph() async throws {
        let app = try app()
        let long = String(repeating: "Many words that need room. ", count: 30).trimmingCharacters(in: .whitespaces)
        for count in 30 ... 40 {
            open("@clear\n" + list(count) + "@text \"## Later\"\n@text \"\(long)\"\n", on: app)
            XCTAssertEqual(all(app), things(1 ... count) + ["Later", long])
            assertReadable(app)
        }
        await app.shutdown()
    }

    func testALostLineIsSaidWhicheverSheetItWasFor() async throws {
        let app = try app()
        open(list(50), on: app)
        answer("@code broken\n@text \"- Milk\"\n@text 3 \"- Bread\"\n@code broken\n", to: "Add to this", on: app)
        XCTAssertEqual(say("Copy that board", app), .says("2 lines did not come through. The rest is copied."))
        await app.shutdown()
    }

    /// What is too much for one answer is dropped, and that has to be said.
    func testMoreThanAnAnswerHoldsIsSaid() async throws {
        let app = try app()
        open(list(200), on: app)
        XCTAssertEqual(all(app), things(1 ... 180))
        XCTAssertEqual(say("Copy that", app), .says("20 lines did not come through. The rest is copied."))
        await app.shutdown()
    }

    // MARK: Closed, cleared and gone on with

    /// The old second sheet belongs to a text that is gone.
    func testAnotherTextDoesNotGetTheOldSheets() async throws {
        for between in ["@clear\n", ""] {
            let app = try app()
            open(list(60), on: app)
            answer("@board text \"Trip\"\n@text \"- Tent\"\n" + between + list(50, "Home"), to: "Make it shorter, and the same for home", on: app)
            XCTAssertEqual(titles(app).suffix(2), ["Home", "Home (2)"])
            XCTAssertEqual(all(app).suffix(50), things(1 ... 50)[...])
            await app.shutdown()
        }
    }

    func testASheetThatWasClosedComesBackWithTheRest() async throws {
        let app = try app()
        _ = app.drawings.begin(question: "Write it down", on: TwoDisplays.pictures(), isDrawing: true, isGrowing: true)
        _ = app.drawings.words(in: list(45))
        app.drawings.close(app.drawings.boards[1].id)
        _ = app.drawings.words(in: "@text \"- Milk\"\n") + app.drawings.finish()
        XCTAssertEqual(all(app), things(1 ... 40))
        app.drawings.resume(isDrawing: true)
        _ = app.drawings.words(in: "@text \"- Bread\"\n") + app.drawings.finish()
        XCTAssertEqual(all(app), things(1 ... 45) + ["Milk", "Bread"])
        XCTAssertEqual(say("Copy that", app), .says("Copied."))
        XCTAssertEqual(pasted?.components(separatedBy: "\n").count, 47)
        await app.shutdown()
    }

    /// A rung that is held back can name its board once more and repeat what is there, on both sheets.
    func testAHeldHintRepeatsNothingOnTwoSheets() async throws {
        let app = try app()
        open(list(45), on: app)
        app.drawings.resume(isDrawing: true)
        _ = app.drawings.words(in: list(45) + "@text \"- And this\"\n") + app.drawings.finish()
        XCTAssertEqual(all(app), things(1 ... 45) + ["And this"])
        await app.shutdown()
    }

    // MARK: Where they are

    func testASheetGrowsInFewStepsAndItsTopStays() async throws {
        let app = try app()
        _ = app.drawings.begin(question: "Write it down", on: TwoDisplays.pictures(), isDrawing: true)
        var frames: [CGRect] = [], late = 0.0
        app.drawings.now = { .now.addingTimeInterval(late) }
        for line in list(25).split(separator: "\n") {
            _ = app.drawings.words(in: line + "\n")
            late += 1  // slower than a short text, so it is there while it is written
            if let frame = app.drawings.boards.first?.frame, frame != frames.last { frames.append(frame) }
        }
        XCTAssertLessThanOrEqual(frames.count, 3, "\(frames)")
        XCTAssertEqual(Set(frames.map(\.maxY)).count, 1, "\(frames)")
        XCTAssertEqual(Set(frames.map(\.minX)).count, 1, "\(frames)")
        await app.shutdown()
    }

    func testTheFirstSheetIsLeftOfTheSecond() async throws {
        let app = try app()
        open(list(48), on: app)
        let frames = app.drawings.boards.map(\.frame)
        XCTAssertLessThanOrEqual(frames[0].maxX, frames[1].minX, "\(frames)")
        XCTAssertEqual(frames[0].maxY, frames[1].maxY, "their tops are level")
        XCTAssertTrue(TwoDisplays.laptop.visibleFrame.contains(frames[1]))
        await app.shutdown()
    }

    /// On a wide display they stand next to each other and not at its two ends, and a third one goes on the same way.
    func testSheetsStandInARow() async throws {
        let drawings = Drawings(displays: { [TwoDisplays.large] }, pointer: { CGPoint(x: 300, y: 500) })
        _ = drawings.begin(question: "Write it down", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: list(170)) + drawings.finish()
        let frames = drawings.boards.map(\.frame)
        XCTAssertEqual(frames.count, 3)
        for (left, right) in zip(frames, frames.dropFirst()) {
            XCTAssertEqual(right.minX - left.maxX, 24, accuracy: 1, "\(frames)")
            XCTAssertEqual(right.maxY, left.maxY)
        }
        XCTAssertTrue(TwoDisplays.large.visibleFrame.contains(frames[0]))
    }

    /// Where a person put it, or what they point at, it stays.
    func testAFirstSheetThatWasMovedByHandStays() async throws {
        let app = try app()
        open(list(40), on: app)
        app.drawings.move(app.drawings.boards[0].id, to: CGPoint(x: 800, y: 94))
        let place = app.drawings.boards[0].frame
        answer((41 ... 48).map { "@text \"- Thing \($0)\"\n" }.joined(), to: "Go on with this", on: app)
        XCTAssertEqual(app.drawings.boards.count, 2)
        XCTAssertEqual(app.drawings.boards[0].frame, place)
        XCTAssertFalse(app.drawings.boards[1].frame.intersects(place))
        await app.shutdown()
    }
}
