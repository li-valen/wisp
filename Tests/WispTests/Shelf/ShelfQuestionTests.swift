import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Whole questions and what they leave on the shelf, and sentences that the shelf answers itself.
@MainActor
final class ShelfQuestionTests: ShelfTestCase {
    private static let question = "Pourquoi xylophone zebra?"
    private static let mathAnswer = "Quixotic words are spoken.\n@circle 10 20 30 40 \"Marked thing\"\n" + ShelfFixture.math + "Farewell pumpernickel."

    // MARK: Keeping

    func testABoardIsKeptWhenItsAnswerEndsAndHoldsNothingOfTheConversation() async throws {
        let app = try await app()
        try await ask(app, Self.question, answer: Self.mathAnswer)
        let files = try files()
        XCTAssertEqual(files.count, 1)
        XCTAssertTrue(files[0].contains("Rank and nullity"))
        for word in ["Pourquoi", "xylophone", "zebra", "Quixotic", "spoken", "Farewell", "pumpernickel", "circle", "Marked", "base64", "jpeg", "screen"] {
            XCTAssertFalse(files[0].localizedCaseInsensitiveContains(word), word)
        }
        await app.shutdown()
    }

    func testAnUnfinishedAnswerIsNotOnTheShelfAndAStoppedOneIs() async throws {
        let app = try await app()
        // Much longer than a board waits for the rest of an answer.
        StubAPI.answer = ["@board flow \"Steps\"\n@node a \"One\"\n", "@node b \"Two\"\n"] + Array(repeating: "Then.\n", count: 40)
        StubAPI.pace = 0.15
        app.ask("How?")
        try await eventually("two nodes") { app.drawings.boards.first?.board.ink.nodes.count == 2 }
        XCTAssertEqual(app.shelf.entries, [])
        app.cancel()
        XCTAssertEqual(app.shelf.entries.map(\.title), ["Steps"])
        await app.shutdown()
        XCTAssertEqual(try files().count, 1, "Quitting waits for the file")
    }

    func testBoardsThatLeaveTheScreenAreKept() async throws {
        let app = try await app()
        for title in ["A", "B", "C", "D", "E"] { try await ask(app, "And then?", answer: "@board flow \"\(title)\"\n@node a \"One\"\nSo.") }
        // Nobody ever sees the last one, because it is cleared before its words come.
        try await ask(app, "Who won?", answer: "@board flow \"F\"\n@node a \"One\"\n@clear\nThey did.")
        XCTAssertEqual(app.drawings.boards, [])
        XCTAssertEqual(app.shelf.entries.map(\.title), ["E", "D", "C", "B", "A"])
        await app.shutdown()
    }

    /// The one that they point at, or else the newest. A pinned one only goes if they point at it.
    func testABoardIsClosedByName() async throws {
        let app = try await app()
        for title in ["A", "B", "C", "D"] { try await ask(app, "And then?", answer: "@board flow \"\(title)\"\n@node a \"One\"\nSo.") }
        let titles = { app.drawings.boards.map(\.board.title) }
        app.drawings.togglePin(app.drawings.boards[0].id)
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Close the board.", isSpoken: true)), .done)
        XCTAssertEqual(titles(), ["A", "B", "C"])
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Close this board", board: app.drawings.boards[1])), .done)
        XCTAssertEqual(titles(), ["A", "C"])
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Close all boards")), .done)
        XCTAssertEqual(titles(), ["A"])
        XCTAssertNil(app.ownAnswer(to: Sentence(text: "Close the board")), "Claude may know which one they mean")
        XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Close the board", board: app.drawings.boards[0])), .done)
        XCTAssertEqual(titles(), [])
        await app.shutdown()
    }

    func testARefusedAnswerLeavesTheShelfAsItWas() {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
        var kept: [[OpenBoard]] = []
        drawings.onKeep = { kept += [$0] }
        _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@board flow \"Bad\"\n@node a \"One\"\n@board flow \"Worse\"\n@node a \"One\"\n")
        drawings.togglePin(drawings.boards[0].id)
        drawings.withdraw()
        XCTAssertEqual(kept, [])
        drawings.forget()
        _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@board flow \"Good\"\n@node a \"One\"\n@board flow \"Better\"\n@node a \"One\"\n")
        drawings.close(drawings.boards[0].id)
        XCTAssertEqual(kept, [], "Until the answer is over")
        _ = drawings.finish()
        XCTAssertEqual(kept.map { $0.map(\.board.title) }, [["Good", "Better"]], "Also the one that was closed meanwhile")
        drawings.stop()
        drawings.togglePin(drawings.boards[0].id)
        XCTAssertEqual(kept.count, 2)
        XCTAssertTrue(kept[1][0].isPinned)
        _ = drawings.begin(question: "Next", on: TwoDisplays.pictures(), isDrawing: true)
        drawings.togglePin(drawings.boards[0].id)
        XCTAssertEqual(kept.count, 3, "This answer did not draw on it, so there is nothing to wait for")
        drawings.withdraw()
    }

    func testWithTheSwitchOffNoFileIsWritten() async throws {
        let app = try await app()
        app.defaults.set(false, forKey: Switch.boards.rawValue)
        try await ask(app, "Why?", answer: ShelfFixture.flow + "So.")
        app.drawings.togglePin(try XCTUnwrap(app.drawings.boards.first).id)
        await app.shelf.settle()
        XCTAssertEqual(app.shelf.entries, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: boardsFolder.path))
        await app.shutdown()
    }

    // MARK: Forgetting

    func testForgettingTheConversationRemovesItsLooseBoards() async throws {
        let app = try await app()
        for title in ["Loose", "Pinned", "Copied", "Saved"] {
            try await ask(app, "And then?", answer: "@board flow \"\(title)\"\n@node a \"One\"\nSo.")
            let board = try XCTUnwrap(app.drawings.boards.last)
            if title == "Pinned" { app.drawings.togglePin(board.id) }
            if title == "Copied" { let problem = await app.drawings.export(board.id, .copy); XCTAssertNil(problem) }
            if title == "Saved" { let problem = await app.drawings.export(board.id, .png); XCTAssertNil(problem) }
        }
        XCTAssertEqual(app.shelf.entries.count, 4)
        XCTAssertNotNil(clipboard.data(forType: .png))
        XCTAssertNotNil(clipboard.data(forType: .pdf))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: picturesFolder.path).count, 1)
        app.clearHistory()
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["Pinned"])
        XCTAssertEqual(app.shelf.entries.map(\.title), ["Saved", "Copied", "Pinned"])
        await app.shelf.settle()
        XCTAssertEqual(try files().count, 3)
        XCTAssertFalse(try files().contains { $0.contains("Loose") })
        await app.shutdown()
    }

    func testADeletedBoardDoesNotComeBack() async throws {
        let app = try await app()
        try await ask(app, "How?", answer: ShelfFixture.flow + "So.")
        try await ask(app, "And then?", answer: ShelfFixture.tree + "So.")
        app.deleteBoard(try XCTUnwrap(app.shelf.entries.first).id)
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["From click to page"])
        XCTAssertEqual(app.shelf.entries.map(\.kind), ["flow"])
        app.deleteAllBoards()
        XCTAssertEqual(app.drawings.boards, [])
        await app.shelf.settle()
        XCTAssertEqual(try files(), [])
        await app.shutdown()
    }

    // MARK: Asking the shelf

    func testBringingABoardBackAsksNobody() async throws {
        let app = try await appWithBoards([ShelfFixture.flow, ShelfFixture.math, ShelfFixture.diagram])
        let time = ContinuousClock().measure { app.ask("Bring back the rank nullity board") }
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["Rank and nullity"])
        XCTAssertLessThan(time, .milliseconds(100))
        XCTAssertEqual(app.phase, .idle)
        let frame = app.drawings.boards[0].frame
        XCTAssertTrue(TwoDisplays.laptop.visibleFrame.contains(frame))
        XCTAssertFalse(frame.contains(CGPoint(x: 700, y: 500)), "A free place is not under the pointer")
        app.ask("Bring back the board where the server is asked")
        try await eventually("Claude was asked, because there is no such board") { StubAPI.questions.count == 1 }
        await app.shutdown()
    }

    func testAnUnknownTitleGoesToClaude() async throws {
        let app = try await appWithBoards([ShelfFixture.flow])
        var shown: [String] = []
        app.shelf.onShow = { shown += [$0] }
        try await ask(app, "Bring back the snake lemma board", answer: "There is none.")
        XCTAssertEqual(app.lastReply, "There is none.")
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(shown, [])
        await app.shutdown()
    }

    func testSeveralGoodMatchesAndAllBoardsOpenTheShelf() async throws {
        let app = try await appWithBoards([ShelfFixture.math, ShelfFixture.math, ShelfFixture.flow])
        var shown: [String] = []
        app.shelf.onShow = { shown += [$0] }
        app.ask("Bring back the rank nullity board")
        app.ask("Show my boards")
        XCTAssertEqual(shown, ["rank nullity", ""])
        XCTAssertEqual(app.drawings.boards, [])
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testTheLastBoardIsTheNewestThatIsNotOpen() async throws {
        let app = try await appWithBoards([ShelfFixture.flow, ShelfFixture.math])
        app.ask("Bring back the last board")
        app.ask("Bring back the last board")
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["From click to page", "Rank and nullity"])
        XCTAssertFalse(app.drawings.boards[0].frame.intersects(app.drawings.boards[1].frame))
        await app.shutdown()
    }

    /// The shelf needs neither a connection nor a picture of the screen.
    func testTheShelfOpensBeforeTheSetupIsDone() async throws {
        let app = try await appWithBoards(
            [ShelfFixture.math], permissions: PermissionReader(screen: { false }, microphone: { false }, speech: { false }, accessibility: { false })
        )
        app.ask("Bring back the rank nullity board")
        XCTAssertEqual(app.drawings.boards.count, 1)
        XCTAssertEqual(app.phase, .idle)
        await app.shutdown()
    }

    func testASpokenSentenceOpensTheBoardToo() async throws {
        let earlier = BoardShelf(folder: boardsFolder)
        earlier.keep(ShelfFixture.entry(ShelfFixture.math))
        await earlier.settle()
        let app = try await app(SpokenScript(finalText: "Bring back the rank nullity board."))
        app.beginListening()
        try await Task.sleep(for: .milliseconds(700))
        app.finishListening()
        try await eventually("the board opened") { !app.drawings.boards.isEmpty }
        try await eventually("it is done") { app.phase == .idle }
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertFalse(app.hasMemory)
        await app.shutdown()
    }

    // MARK: After reopening

    func testAReopenedBoardIsLikeAnyOther() async throws {
        let app = try await appWithBoards([ShelfFixture.flow, ShelfFixture.tree])
        let entry = try XCTUnwrap(app.shelf.entries.first { $0.kind == "flow" })
        XCTAssertTrue(app.reopen(entry))
        XCTAssertTrue(app.reopen(entry), "Twice is once")
        XCTAssertEqual(app.drawings.boards.map(\.id), [entry.id])
        try await ask(app, "Add a step after this", answer: "@node f \"You read it\" result\n@edge e f\nThen you read it.")
        let stream = try XCTUnwrap(StubAPI.questions.last?.httpBodyStream)
        stream.open()
        defer { stream.close() }
        let body = String(describing: try JSONSerialization.jsonObject(with: stream))
        XCTAssertTrue(body.contains("Ask the server"), "The draw lines go along")
        XCTAssertEqual(app.drawings.boards.first?.board.ink.nodes.last?.text, "You read it")
        XCTAssertEqual(app.shelf.entries.count, 2)
        XCTAssertEqual(app.shelf.entries[0].id, entry.id, "It is the newest now")
        XCTAssertTrue(app.shelf.entries[0].matches("you read it"))
        app.drawings.togglePin(entry.id)
        XCTAssertTrue(app.shelf.entries[0].isPinned)
        app.drawings.move(entry.id, to: CGPoint(x: 50, y: 100))
        XCTAssertTrue(app.drawings.boards[0].isHandPlaced)
        app.clearHistory()
        XCTAssertEqual(app.shelf.entries.count, 2, "Boards from another day are not this conversation's")
        await app.shutdown()
    }

    func testOpeningABoardWhileClaudeDrawsDisturbsNothing() async throws {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
        let entry = ShelfFixture.entry(ShelfFixture.math, isPinned: true)
        for title in ["A", "B"] {
            _ = drawings.begin(question: "Next", on: TwoDisplays.pictures(), isDrawing: true)
            _ = drawings.words(in: "@board flow \"\(title)\"\n@node a \"One\"\n") + drawings.finish()
        }
        _ = drawings.begin(question: "Next", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@board flow \"C\"\n@node a \"One\"\n")
        let id = drawings.boards[2].id
        drawings.open(entry.board, id: entry.id, isPinned: entry.isPinned)
        drawings.open(ShelfFixture.entry(ShelfFixture.tree).board, id: UUID(), isPinned: false)
        _ = drawings.words(in: "@node b \"Two\"\n") + drawings.finish()
        XCTAssertEqual(drawings.boards.map(\.board.title), ["A", "B", "C", "Rank and nullity", "Subspaces"])
        XCTAssertEqual(drawings.boards[2].id, id)
        XCTAssertEqual(drawings.boards[2].board.ink.nodes.count, 2)
        XCTAssertTrue(drawings.boards[3].isPinned)
    }

    func testARefusedAnswerLeavesWhatTheUserDidMeanwhile() async throws {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
        let (old, other) = (ShelfFixture.entry(ShelfFixture.tree), ShelfFixture.entry(ShelfFixture.math))
        drawings.open(old.board, id: old.id, isPinned: false)
        var kept: [OpenBoard] = []
        drawings.onKeep = { kept += $0 }
        _ = drawings.begin(question: "Add W to the tree", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@node w \"$W$\"\n@edge v w\n")
        drawings.togglePin(old.id)
        drawings.open(other.board, id: other.id, isPinned: false)
        drawings.withdraw()
        XCTAssertEqual(drawings.boards.map(\.id), [old.id, other.id])
        XCTAssertEqual(drawings.boards[0].board.ink.nodes.count, 2, "Without what the answer added")
        XCTAssertEqual(kept.map(\.id), [old.id])
        XCTAssertEqual(kept.map(\.board), [drawings.boards[0].board])
        XCTAssertEqual(kept.map(\.isPinned), [true], "The shelf hears of the pin")
    }
}
