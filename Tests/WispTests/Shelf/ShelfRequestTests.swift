import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// What the shelf does with a sentence: the right board, the shelf with the right search, or a question for Claude.
@MainActor
final class ShelfRequestTests: ShelfTestCase {
    private func flow(_ title: String, _ words: String = "One") -> String { "@board flow \"\(title)\"\n@node a \"\(words)\"\n" }

    private func titles(_ app: AppState) -> [String] { app.drawings.boards.map(\.board.title) }

    // MARK: By name

    func testTheShelfShowsTheBoardsThatFitEquallyWell() async throws {
        let app = try await appWithBoards([flow("Rank-nullity theorem"), flow("Rank-nullity theorem", "Two"), flow("Weather")])
        var shown: [String] = []
        app.shelf.onShow = { shown += [$0] }
        app.ask("Bring back the rank and nullity board")
        XCTAssertEqual(shown, ["rank and nullity"])
        let sheets = ShelfModel(state: app, search: try XCTUnwrap(shown.first)).days.flatMap(\.rows).flatMap { $0 }
        XCTAssertEqual(sheets.map(\.title), ["Rank-nullity theorem", "Rank-nullity theorem"])
        await app.shutdown()
    }

    func testOpeningSomethingOnTheScreenIsForClaude() async throws {
        let app = try await appWithBoards([flow("Orthogonal projection"), flow("Roots", "Newton's method"), flow("Kernels", "A project of ours")])
        for (count, sentence) in ["Open the project timeline", "Open a new board", "Open the new board", "Show me the project board"].enumerated() {
            try await ask(app, sentence, answer: "I see.")
            XCTAssertEqual(StubAPI.questions.count, count + 1, sentence)
        }
        XCTAssertEqual(titles(app), [])
        await app.shutdown()
    }

    func testShowingOrOpeningABoardByItsTitleAsksNobody() async throws {
        let app = try await appWithBoards([flow("Rank and nullity"), flow("Eigenvalues"), flow("Weather")])
        app.ask("Show me the rank nullity board")
        XCTAssertEqual(titles(app), ["Rank and nullity"])
        app.ask("Open the eigenvalue board")
        XCTAssertEqual(titles(app), ["Rank and nullity", "Eigenvalues"])
        var shown: [String] = []
        app.shelf.onShow = { shown += [$0] }
        app.ask("Show my board")
        XCTAssertEqual(shown, [""])
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    /// Whoever says "reopen the tab" means the browser, whatever letters are on a board.
    func testSomethingThatIsNotCalledABoardNeedsItsWholeWords() async throws {
        let app = try await appWithBoards([flow("Looking up a name", "Ask the database"), flow("Kernels", "A mapping to zero"), flow("Rank and nullity")])
        for (count, sentence) in ["Reopen the tab", "Bring back the app"].enumerated() {
            try await ask(app, sentence, answer: "Press Command Shift T.")
            XCTAssertEqual(StubAPI.questions.count, count + 1, sentence)
        }
        XCTAssertEqual(titles(app), [])
        app.ask("Bring back rank nullity")
        app.ask("Bring back the mapping")
        app.ask("Bring back the data board")
        XCTAssertEqual(titles(app), ["Rank and nullity", "Kernels", "Looking up a name"], "Letters are enough for a board")
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    // MARK: The last one

    /// The first board has the word on it, and the second one was closed.
    func testReopeningItOpensWhatWasClosed() async throws {
        let app = try await appWithBoards([flow("Kernels", "What is in it"), flow("Weather")])
        try await ask(app, "Reopen it", answer: "I can't.")
        XCTAssertEqual(StubAPI.questions.count, 1, "No board was closed, so it is something else")
        app.ask("Bring back the weather board")
        app.drawings.close(app.drawings.boards[0].id)
        app.ask("Reopen it")
        XCTAssertEqual(titles(app), ["Weather"])
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testAskingForAChartBringsAChart() async throws {
        let app = try await appWithBoards([ShelfFixture.math, ShelfFixture.chart, ShelfFixture.tree, flow("Steps")])
        for sentence in ["Bring back the chart", "Bring back the tree"] { app.ask(sentence) }
        XCTAssertEqual(titles(app), ["Coffee, cups a day", "Subspaces"])
        app.ask("Bring back the board")
        XCTAssertEqual(titles(app).last, "Rank and nullity")
        try await ask(app, "Bring back the timeline", answer: "There is none.")
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// The words for kinds are in WispCore, which does not know the boards.
    func testEveryKindThatCanBeAskedForExists() {
        // "Diagram" is said about any board, and "text" in every editor (`ShelfPhrase.TextKind`).
        let kinds = BoardKind.allCases.map(\.rawValue) + MathBoardKind.allCases.filter { $0 != .diagram && $0 != .text }.map(\.rawValue)
        for kind in kinds {
            let word = kind == BoardKind.compare.rawValue ? "comparison" : kind
            XCTAssertEqual(ShelfPhrase("Bring back the \(word)"), .bringBackLast(kind: kind), kind)
        }
    }

    func testABoardThatClaudeClearedOrThatMadeRoomWasClosedToo() {
        let drawings = Drawings(displays: { [TwoDisplays.laptop] }, pointer: { .zero })
        func answer(_ text: String) { _ = drawings.begin(question: "Next", on: TwoDisplays.pictures(), isDrawing: true); _ = drawings.words(in: text) + drawings.finish() }
        for title in ["A", "B", "C"] { answer(flow(title)) }
        let ids = drawings.boards.map(\.id)
        XCTAssertEqual(drawings.closedIDs, [])
        answer(flow("D"))
        XCTAssertEqual(drawings.closedIDs, [ids[0]], "A laptop has room for three")
        drawings.close(ids[2])
        let last = drawings.boards.last?.id
        answer("@clear\nDone.")
        XCTAssertEqual(drawings.closedIDs, [ids[0], ids[2], ids[1], last])
        drawings.open(ShelfFixture.entry(flow("A")).board, id: ids[0], isPinned: false)
        drawings.close(ids[0])
        XCTAssertEqual(drawings.closedIDs, [ids[2], ids[1], last, ids[0]])
    }

    func testTheLastBoardIsTheOneThatWasClosedLast() async throws {
        let app = try await app()
        for title in ["A", "B", "C"] { try await ask(app, "And then?", answer: flow(title) + "So.") }
        let ids = app.drawings.boards.map(\.id)
        app.drawings.close(ids[2])
        app.drawings.close(ids[0])
        app.ask("Bring back the board")
        XCTAssertEqual(titles(app), ["B", "A"])
        app.ask("Bring back the last board")
        XCTAssertEqual(titles(app), ["B", "A", "C"])
        await app.shutdown()
    }

    // MARK: Already open

    func testABoardThatIsOpenAlreadyIsPointedAt() async throws {
        let app = try await appWithBoards([ShelfFixture.math])
        var places: [CGPoint] = []
        app.onPoint = { places += [$0] }
        app.ask("Bring back the rank nullity board")
        XCTAssertEqual(places, [], "A board that opens is easy to see")
        let frame = try XCTUnwrap(app.drawings.boards.first).frame
        app.ask("Bring back the rank nullity board")
        XCTAssertEqual(places.count, 1)
        XCTAssertTrue(frame.insetBy(dx: -1, dy: -1).contains(try XCTUnwrap(places.first)))
        XCTAssertEqual(app.drawings.boards.map(\.frame), [frame], "It stays where it is")
        app.ask("Bring back the math board")
        XCTAssertEqual(places.count, 2, "There is no other one")
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }
}
