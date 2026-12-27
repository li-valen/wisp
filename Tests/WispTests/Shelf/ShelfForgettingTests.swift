import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// What Forget conversation does to the boards, and what it says about it.
@MainActor
final class ShelfForgettingTests: ShelfTestCase {
    private static let addition = "@node f \"Mail from Ann\" result\n@edge e f\nThere."

    /// A board from another day, opened again and changed by a question.
    private func appWithAChangedBoard() async throws -> (AppState, ShelfEntry) {
        let app = try await appWithBoards([ShelfFixture.flow])
        let entry = try XCTUnwrap(app.shelf.entries.first)
        XCTAssertTrue(app.reopen(entry))
        try await ask(app, "Add a step after this", answer: Self.addition)
        XCTAssertTrue(try files()[0].contains("Mail from Ann"))
        return (app, entry)
    }

    func testAnOlderBoardGoesBackToWhatItWas() async throws {
        let (app, entry) = try await appWithAChangedBoard()
        app.clearHistory()
        await app.shelf.settle()
        XCTAssertEqual(app.shelf.entries, [entry])
        XCTAssertFalse(try files()[0].contains("Mail from Ann"))
        await app.shutdown()
    }

    func testAnOlderBoardKeepsItsChangesWhenItWasPinned() async throws {
        let (app, entry) = try await appWithAChangedBoard()
        app.drawings.togglePin(entry.id)
        app.clearHistory()
        await app.shelf.settle()
        XCTAssertTrue(try files()[0].contains("Mail from Ann"))
        await app.shutdown()
    }

    func testWhatWasForgottenCanBePutBackUntilThePanelCloses() async throws {
        let (app, entry) = try await appWithAChangedBoard()
        try await ask(app, "And then?", answer: ShelfFixture.tree + "So.")
        let before = app.shelf.entries
        let warning = "Also deletes 1 board from this conversation and puts 1 older board back as it was. Pinned, copied and saved ones stay."
        XCTAssertEqual(app.shelf.forgettable.warning, warning)
        app.isPanelOpen = true
        app.clearHistory()
        XCTAssertEqual(app.shelf.entries, [entry])
        XCTAssertEqual(app.shelf.forgotten?.summary, "1 board deleted, 1 older board put back as it was.")
        XCTAssertNil(app.shelf.forgettable.warning)
        app.shelf.undoForgetting()
        XCTAssertEqual(app.shelf.entries, before)
        XCTAssertNil(app.shelf.forgotten)
        await app.shelf.settle()
        XCTAssertEqual(try files().count, 2)
        app.clearHistory()
        XCTAssertEqual(app.shelf.entries, before, "They belong to no conversation any more")
        try await ask(app, "And then?", answer: ShelfFixture.chart + "So.")
        app.clearHistory()
        XCTAssertNotNil(app.shelf.forgotten)
        app.isPanelOpen = false
        XCTAssertNil(app.shelf.forgotten)
        await app.shutdown()
    }

    func testTheWordsFitTheNumberOfBoards() {
        let board = ShelfEntry(title: "A", kind: "flow", date: .now, lines: [])
        func forgotten(_ deleted: Int, _ reverted: Int) -> ForgottenBoards {
            ForgottenBoards(deleted: Array(repeating: board, count: deleted), reverted: Array(repeating: board, count: reverted))
        }
        XCTAssertNil(forgotten(0, 0).warning)
        XCTAssertEqual(forgotten(15, 0).warning, "Also deletes 15 boards from this conversation. Pinned, copied and saved ones stay.")
        XCTAssertEqual(forgotten(0, 2).warning, "Also puts 2 older boards back as they were. Pinned, copied and saved ones stay.")
        XCTAssertEqual([forgotten(15, 0), forgotten(0, 2)].map(\.summary), ["15 boards deleted.", "2 older boards put back as they were."])
    }

    func testAnOlderBoardThatWasDeletedStaysDeleted() async throws {
        let (app, entry) = try await appWithAChangedBoard()
        app.deleteBoard(entry.id)
        app.clearHistory()
        XCTAssertEqual(app.shelf.entries, [])
        await app.shelf.settle()
        XCTAssertEqual(try files(), [])
        await app.shutdown()
    }

    func testAPinThatWasTakenOffWithTheSwitchOffDoesNotCountEither() async throws {
        let app = try await app()
        try await ask(app, "How?", answer: ShelfFixture.flow + "So.")
        let id = try XCTUnwrap(app.drawings.boards.first).id
        app.drawings.togglePin(id)
        app.defaults.set(false, forKey: Switch.boards.rawValue)
        app.drawings.togglePin(id)
        XCTAssertEqual(app.shelf.entries.map(\.isPinned), [false])
        await app.shelf.settle()
        XCTAssertTrue(try files()[0].contains("\"isPinned\" : true"))
        app.shelf.keep(ShelfEntry(try XCTUnwrap(app.drawings.boards.first)))
        await app.shelf.settle()
        XCTAssertTrue(try files()[0].contains("\"isPinned\" : false"), "The file hears of it with the next change that is kept")
        app.clearHistory()
        XCTAssertEqual(app.shelf.entries, [])
        await app.shutdown()
    }

    func testABoardThatWasPinnedWithTheSwitchOffStays() async throws {
        let app = try await app()
        try await ask(app, "How?", answer: ShelfFixture.flow + "So.")
        app.defaults.set(false, forKey: Switch.boards.rawValue)
        let before = try files()
        app.drawings.togglePin(try XCTUnwrap(app.drawings.boards.first).id)
        await app.shelf.settle()
        XCTAssertEqual(try files(), before, "Nothing is written")
        app.clearHistory()
        XCTAssertEqual(app.shelf.entries.map(\.title), ["From click to page"])
        await app.shelf.settle()
        XCTAssertEqual(try files().count, 1)
        await app.shutdown()
    }
}
