import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Text boards while an answer draws them: beside what is there, on as many boards as they need, and never without a line.
@MainActor
final class TextBoardTests: XCTestCase {
    private var display = TwoDisplays.laptop
    private var kept: [OpenBoard] = []
    private lazy var drawings: Drawings = {
        let drawings = Drawings(displays: { [unowned self] in [display] }, pointer: { CGPoint(x: 700, y: 500) })
        drawings.onKeep = { [unowned self] in kept += $0 }
        return drawings
    }()

    private func answer(_ text: String, to question: String = "Write it down", inPiecesOf length: Int = 1000, isDrawing: Bool = true) -> String {
        _ = drawings.begin(question: question, on: TwoDisplays.pictures(), isDrawing: isDrawing)
        let cuts = stride(from: 0, to: text.count, by: length).map { String(text.dropFirst($0).prefix(length)) }
        return cuts.map { drawings.words(in: $0) }.joined() + drawings.finish()
    }

    private func texts(_ board: OpenBoard) -> [String] { board.board.page?.lines.map(\.content.text) ?? [] }
    private func list(_ count: Int, _ title: String = "Trip") -> String {
        "@board text \"\(title)\"\n" + (1 ... count).map { "@text \"- Thing \($0)\"\n" }.joined()
    }

    func testOnlyTheWordsAreSpoken() {
        XCTAssertEqual(answer("Here is a reply.\n" + ShelfFixture.text), "Here is a reply.\n")
        XCTAssertEqual(drawings.boards.map(\.board.title), ["Reply to Anna"])
        XCTAssertTrue(drawings.hasDrawn)
        XCTAssertEqual(drawings.boards[0].lostLines, 0)
    }

    // MARK: More than one board holds

    func testALongTextGoesOnOnAnotherBoardWithoutLosingALine() {
        for length in [7, 100_000] {
            _ = answer("@clear\n" + list(70), inPiecesOf: length)
            XCTAssertEqual(drawings.boards.map(\.board.title), ["Trip", "Trip (2)"])
            XCTAssertEqual(drawings.boards.flatMap(texts), (1 ... 70).map { "Thing \($0)" })
            for board in drawings.boards {
                guard case let .sheet(.text(page)) = board.laidOut else { return XCTFail("no text") }
                XCTAssertTrue(page.isReadable)
                XCTAssertTrue(display.visibleFrame.contains(board.frame), "\(board.frame)")
            }
            XCTAssertFalse(drawings.boards[0].frame.intersects(drawings.boards[1].frame), "side by side")
        }
        XCTAssertEqual(Set(kept.map(\.board.title)), ["Trip", "Trip (2)"], "both go on the shelf")
    }

    func testAHeadingIsNeverTheLastThingOnABoard() {
        // As many lines as there is room for, and then a heading.
        for count in 35 ... 42 {
            _ = answer("@clear\n" + list(count) + "@text \"## Later\"\n@text \"- Last thing\"\n")
            XCTAssertNotEqual(drawings.boards.first?.board.page?.lines.last?.content.kind, .heading, "\(count)")
            XCTAssertEqual(drawings.boards.flatMap(texts).suffix(2), ["Later", "Last thing"], "\(count)")
        }
    }

    func testMoreThanSixtyShortLinesNeedAnotherBoardOnTheLargestDisplay() {
        display = Display(frame: CGRect(x: 0, y: 0, width: 3840, height: 2160), visibleFrame: CGRect(x: 0, y: 0, width: 3840, height: 2100))
        _ = answer("@board text \"Code\"\n" + (1 ... 61).map { "@code \"\($0)\"\n" }.joined())
        XCTAssertEqual(drawings.boards.map { texts($0).count }, [60, 1])
        XCTAssertEqual(drawings.boards[0].paper.width, TextPageLayout.widest, "longer lines are hard to read")
    }

    func testABoardThatWasClosedStaysClosedWhileTheTextGoesOn() {
        _ = drawings.begin(question: "Write it down", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: list(20))
        drawings.close(drawings.boards[0].id)
        _ = drawings.words(in: (21 ... 90).map { "@text \"- Thing \($0)\"\n" }.joined()) + drawings.finish()
        XCTAssertEqual(drawings.boards, [])
    }

    // MARK: Changing it

    func testALineIsChangedInPlace() throws {
        _ = answer(ShelfFixture.text)
        let before = try XCTUnwrap(drawings.boards.first)
        _ = answer("@text 1 \"Dear Anna,\"\n@text 5 \"\"\nMore formal now.", to: "Make this more formal")
        XCTAssertEqual(drawings.boards.map(\.id), [before.id])
        XCTAssertEqual(texts(drawings.boards[0]).first, "Dear Anna,")
        XCTAssertEqual(texts(drawings.boards[0]).count, texts(before).count - 1)
        XCTAssertEqual(drawings.boards[0].frame, before.frame)
    }

    func testTheSameTitleWritesItAnewInItsPlace() {
        _ = answer(list(4))
        let before = drawings.boards[0]
        _ = answer(list(2), to: "Shorter")
        XCTAssertEqual(drawings.boards.map(\.id), [before.id])
        XCTAssertEqual(texts(drawings.boards[0]), ["Thing 1", "Thing 2"])
        XCTAssertEqual(drawings.boards[0].frame, before.frame, "paper never gets smaller")
        _ = answer("@board text \"Another\"\n@text \"a\"\n")
        XCTAssertEqual(drawings.boards.count, 2, "and another title goes beside it")
    }

    func testAPaperKeepsItsSizeUntilSomethingHasNoRoom() {
        _ = drawings.begin(question: "Write it down", on: TwoDisplays.pictures(), isDrawing: true)
        var frames: [CGRect] = []
        for line in list(26).split(separator: "\n") {
            _ = drawings.words(in: line + "\n")
            frames += drawings.boards.map(\.frame)
        }
        XCTAssertEqual(Set(frames.prefix(8).map(\.height)).count, 1)
        XCTAssertEqual(Set(frames.map(\.width)).count, 1)
        XCTAssertEqual(frames.map(\.height), frames.map(\.height).sorted(), "it only gets longer")
    }

    /// A rung that is held back can name its board once more and repeat what is there.
    func testAHeldHintGoesOnUnderTheText() {
        _ = answer(list(3))
        drawings.resume(isDrawing: true)
        _ = drawings.words(in: list(3) + "@text \"- And this\"\n") + drawings.finish()
        XCTAssertEqual(drawings.boards.map(texts), [["Thing 1", "Thing 2", "Thing 3", "And this"]])
    }

    // MARK: What Claude is told

    func testClaudeGetsTheLinesWithTheirNumbers() throws {
        _ = answer(ShelfFixture.text)
        let note = try XCTUnwrap(drawings.begin(question: "Type it here", on: TwoDisplays.pictures(), isDrawing: true))
        XCTAssertTrue(note.contains("@text 1 \"Hi Anna,\"\n@text 2 \"**Friday** at ten works for me."), note)
        XCTAssertTrue(note.contains(BoardText.changingText))
        _ = drawings.finish()
        _ = answer("@clear\n" + ShelfFixture.flow)
        XCTAssertFalse(try XCTUnwrap(drawings.begin(question: "And this?", on: TwoDisplays.pictures(), isDrawing: true)).contains(BoardText.changingText))
    }

    func testClaudeGetsATextFromAllOfItsBoards() throws {
        _ = answer(list(60))
        let note = try XCTUnwrap(drawings.begin(question: "Type it here", on: TwoDisplays.pictures(), isDrawing: true))
        for thing in 1 ... 60 { XCTAssertTrue(note.contains("\"- Thing \(thing)\""), "\(thing)") }
    }

    func testAQuestionFindsTheTextByItsTitle() {
        let boards = [ShelfFixture.text, ShelfFixture.flow].map(ShelfFixture.board)
        XCTAssertEqual(BoardQuestion.subject(of: "Is the reply to Anna rude?", among: boards), 0)
        XCTAssertEqual(BoardQuestion.subject(of: "What is a server?", among: boards), 1)
    }

    func testABoardMayBeForgottenOrMisnamed() {
        _ = answer("@text \"1. One\"\n@text \"2. Two\"\n")
        XCTAssertEqual(drawings.boards.map(texts), [["One", "Two"]])
    }

    func testWithDrawingOffNothingOpens() {
        XCTAssertEqual(answer("Sure.\n" + ShelfFixture.text, isDrawing: false), "Sure.\n")
        XCTAssertEqual(drawings.boards, [])
    }

    func testTheNamesOfItsBoards() {
        for (before, after) in [("Reply", "Reply (2)"), ("Reply (9)", "Reply (10)"), ("Problem (1)", "Problem (1) (2)"), ("", "(2)"), ("(2)", "(3)")] {
            XCTAssertEqual(ContinuedText.title(after: before), after)
        }
        XCTAssertEqual(ContinuedText.title(after: "Reply", besides: ["Reply (2)", "Reply (3)"]), "Reply (4)")
    }
}
