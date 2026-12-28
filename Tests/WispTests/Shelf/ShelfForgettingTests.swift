import SwiftUI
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
        XCTAssertEqual(app.shelf.forgettable.shortWarning, "Also deletes 1 board and resets 1 older one.")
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
        XCTAssertNil(forgotten(0, 0).shortWarning)
        XCTAssertEqual([forgotten(15, 0), forgotten(0, 2)].map(\.shortWarning), ["Also deletes 15 boards.", "Also resets 2 older boards."])
        XCTAssertEqual(forgotten(15, 0).warning, "Also deletes 15 boards from this conversation. Pinned, copied and saved ones stay.")
        XCTAssertEqual(forgotten(0, 2).warning, "Also puts 2 older boards back as they were. Pinned, copied and saved ones stay.")
        XCTAssertEqual([forgotten(15, 0), forgotten(0, 2)].map(\.summary), ["15 boards deleted.", "2 older boards put back as they were."])
    }

    /// It stands in the panel after nearly every answer.
    func testTheWarningIsOneLineInThePanel() {
        let entry = ShelfFixture.entry(ShelfFixture.flow)
        let shelf = BoardShelf()
        func height(_ view: some View) -> CGFloat { NSHostingView(rootView: view.frame(width: PanelView.width - 36)).fittingSize.height }
        let line = height(Text("Last answer").panelCaption())
        let warning = ForgetWarning(shelf: shelf, diary: Diary())
        XCTAssertEqual(height(warning), 0)
        shelf.keep(entry)
        XCTAssertEqual(height(warning), line, accuracy: 1)
        let most = ForgottenBoards(deleted: Array(repeating: entry, count: 88), reverted: Array(repeating: entry, count: 88)).shortWarning ?? ""
        XCTAssertEqual(height(Text(most).panelCaption()), line, accuracy: 1, "Nothing of it is cut off")
    }

    // MARK: What belongs to the conversation

    /// Wisp runs for weeks. Boards of answers that it does not remember any more are not a part of what is forgotten.
    func testOnlyBoardsOfRememberedAnswersAreForgotten() async throws {
        let shelf = BoardShelf()
        let old = ShelfFixture.entry(ShelfFixture.tree)
        shelf.keep(old)
        shelf.answerEnded()
        let changed = ShelfFixture.entry(ShelfFixture.flow)
        shelf.keep(changed)
        for _ in 1 ..< Conversation.limit { shelf.answerEnded() }
        XCTAssertEqual(shelf.forgettable.deleted.count, 2, "Ten answers are remembered")
        // The next answer adds to the second one, and pushes the first answer out.
        let more = ShelfEntry(id: changed.id, title: changed.title, kind: changed.kind, date: .now, isPinned: false, lines: changed.lines + ["@node z \"New\""])
        shelf.keep(more)
        shelf.answerEnded()
        XCTAssertEqual(shelf.forgettable.deleted.map(\.id), [changed.id])
        shelf.forgetConversation()
        XCTAssertEqual(shelf.entries.map(\.id), [old.id])
        // From then on it is like a board from another day.
        shelf.keep(ShelfEntry(id: old.id, title: old.title, kind: old.kind, date: .now, isPinned: false, lines: old.lines + ["@node z \"New\""]))
        XCTAssertEqual(shelf.forgettable.reverted.map(\.id), [old.id])
        shelf.forgetConversation()
        XCTAssertEqual(shelf.entries.map(\.lines), [old.lines])
    }

    func testABoardFromElevenAnswersAgoStays() async throws {
        let app = try await app()
        try await ask(app, "How?", answer: ShelfFixture.flow + "So.")
        for number in 1 ... Conversation.limit { try await ask(app, "Question \(number)", answer: "Answer \(number).") }
        try await ask(app, "And then?", answer: ShelfFixture.tree + "So.")
        XCTAssertEqual(app.shelf.forgettable.deleted.map(\.kind), ["tree"])
        app.clearHistory()
        XCTAssertEqual(app.shelf.entries.map(\.kind), ["flow"])
        await app.shutdown()
    }

    /// The panel says that pinned ones stay, and with keeping off there is no other copy of it.
    func testAPinnedBoardStaysOpen() async throws {
        for isKeeping in [true, false] {
            let app = try await app()
            app.defaults.set(isKeeping, forKey: Switch.boards.rawValue)
            try await ask(app, "How?", answer: ShelfFixture.flow + "So.")
            let pinned = try XCTUnwrap(app.drawings.boards.first)
            app.drawings.togglePin(pinned.id)
            try await ask(app, "And then?", answer: ShelfFixture.tree + "So.")
            app.clearHistory()
            XCTAssertEqual(app.drawings.boards.map(\.id), [pinned.id], "keeping: \(isKeeping)")
            XCTAssertEqual(app.drawings.boards.first?.frame, pinned.frame)
            XCTAssertFalse(app.hasMemory)
            app.deleteAllBoards()
            await app.shutdown()
        }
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
