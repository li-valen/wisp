import WispCore
import XCTest
@testable import Wisp

/// What is deleted, forgotten or locked away stays away: on the disk, and for Claude after a restart.
@MainActor
final class DiaryForgettingTests: DiaryTestCase {
    private static let task = "Sure.\n@do open \"Secret Project\"\n@do key cmd+n\n"

    // MARK: - The note about a stopped task

    /// The note names the steps of the task, so it goes with its question.
    func testADeletedQuestionTakesTheNoteAboutItsTaskAlong() async throws {
        let hands = NotedHands()
        let app = try await app(hands, keeps: true)
        script("Up here.")
        try await ask(app, "Where is Save?")
        try await stop(app, hands, "Open the secret project", answering: Self.task)
        XCTAssertNotNil(app.diary.book.note)
        app.diary.delete(try XCTUnwrap(app.diary.book.entries.last).id)
        let text = try await file(app)
        XCTAssertFalse(text.contains("Secret Project"), text)
        let next = try await restart(app)
        script("Yes.")
        try await ask(next, "What is this?")
        try assertPrompt(lacks: "Secret Project")
        await next.shutdown()
    }

    func testPuttingItBackBringsTheNoteBackToo() async throws {
        let hands = NotedHands()
        let app = try await app(hands, keeps: true)
        try await stop(app, hands, "Open the secret project", answering: Self.task)
        let before = app.diary.book
        app.diary.delete(try XCTUnwrap(before.entries.last).id)
        app.diary.undoDeleting()
        XCTAssertEqual(app.diary.book, before)
        let next = try await restart(app)
        script("Yes.")
        try await ask(next, "Go on")
        try assertPrompt(has: "Secret Project")
        await next.shutdown()
    }

    /// Whoever unlocks the Mac may be somebody else. README says that it is forgotten.
    func testALockTakesTheNoteOutOfTheFileAsWell() async throws {
        let hands = NotedHands()
        let app = try await app(hands, keeps: true)
        try await stop(app, hands, "Open the secret project", answering: Self.task) { $0.macWasLocked() }
        XCTAssertNil(app.hands.log.note)
        XCTAssertNil(app.diary.book.note)
        XCTAssertEqual(app.diary.book.entries.last?.outcome, "Stopped, 1 step done", "the list still says how it went")
        let next = try await restart(app)
        script("Yes.")
        try await ask(next, "What is this?")
        try assertPrompt(lacks: "they stopped it")
        await next.shutdown()
    }

    /// Esc came before Wisp had said a word, so there is no answer that the conversation could go on from.
    func testATaskThatWasStoppedBeforeTheFirstWordIsKnownAfterARestart() async throws {
        let hands = NotedHands()
        let app = try await app(hands, keeps: true)
        try await stop(app, hands, "Open Notes and make a note", answering: "@do open \"Notes\"\n@do key cmd+n\n")
        XCTAssertNil(app.diary.book.entries.last?.answer)
        let next = try await restart(app)
        XCTAssertTrue(next.hasMemory, "there is something to forget")
        XCTAssertEqual(next.lastReply, "")
        script("Yes.")
        try await ask(next, "Go on")
        try assertPrompt(has: "they stopped it")
        await next.shutdown()
    }

    /// In the first moment after the launch, before the file was read.
    func testALockBeforeTheFileWasReadCounts() async throws {
        try write([Self.entry("Open Notes", "Sure.", hoursAgo: 1)], note: "They stopped it.")
        try settings().set(true, forKey: Diary.switchKey)
        let diary = Diary(folder: questionsFolder)
        var recalled: DiaryBook?
        diary.connect(to: try settings()) { recalled = $0; return true }
        diary.forgetNote()
        try await eventually("it was read") { diary.isLoaded }
        XCTAssertEqual(recalled?.entries.count, 1)
        XCTAssertNil(recalled?.note)
        await diary.settle()
        let text = try String(contentsOf: questionsFolder.appending(path: "questions.json"), encoding: .utf8)
        XCTAssertFalse(text.contains("They stopped it."), text)
    }

    // MARK: - The boards of the conversation

    private func draw(_ app: AppState, _ question: String, _ board: String) async throws {
        script("Look here.\n" + board + "So.")
        try await ask(app, question)
        await app.shelf.settle()
    }

    /// The conversation goes on after a restart, so its boards still belong to it.
    func testAfterARestartTheBoardsOfTheConversationAreForgottenWithIt() async throws {
        let first = try await app(keeps: true)
        try await draw(first, "What are subspaces?", ShelfFixture.tree)
        XCTAssertEqual(first.shelf.forgettable.deleted.map(\.title), ["Subspaces"])
        let app = try await restart(first)
        XCTAssertEqual(app.shelf.forgettable.deleted.map(\.title), ["Subspaces"])
        app.clearHistory()
        XCTAssertEqual(app.shelf.entries, [])
        XCTAssertEqual(app.diary.book.entries, [])
        await app.shutdown()
    }

    /// Forgetting says that those stay, and it has to be true after a restart as well.
    func testABoardThatWasCopiedOrPinnedStaysAfterARestart() async throws {
        let first = try await app(keeps: true)
        try await draw(first, "What are subspaces?", ShelfFixture.tree)
        try await draw(first, "How does a page load?", ShelfFixture.flow)
        try await draw(first, "How much coffee is that?", ShelfFixture.chart)
        let (tree, flow) = (try XCTUnwrap(first.shelf.entries.first { $0.kind == "tree" }), try XCTUnwrap(first.shelf.entries.first { $0.kind == "flow" }))
        first.shelf.hold(tree.id)
        first.drawings.togglePin(flow.id)
        let app = try await restart(first)
        XCTAssertEqual(app.shelf.forgettable.deleted.map(\.kind), ["chart"])
        app.clearHistory()
        XCTAssertEqual(Set(app.shelf.entries.map(\.kind)), ["tree", "flow"])
        await app.shutdown()
    }

    /// The last lines of a board that was cut off reach the shelf after the end of the answer was written down.
    func testTheBoardOfAnInterruptedAnswerBelongsToIt() async throws {
        let first = try await app(keeps: true)
        (StubAPI.answer, StubAPI.pace) = (["Look here.\n", ShelfFixture.tree] + Array(repeating: "Then that. ", count: 100), 0.3)
        first.ask("What are subspaces?")
        try await eventually("it draws and talks") { !first.drawings.boards.isEmpty && heard.all.contains("Then that.") }
        first.cancel()
        XCTAssertEqual(first.shelf.entries.count, 1)
        XCTAssertEqual(first.diary.book.entries.map(\.boards), [first.shelf.entries.map(\.id)])
        (StubAPI.answer, StubAPI.pace) = (["Yes."], 0)
        let app = try await restart(first)
        XCTAssertEqual(app.shelf.forgettable.deleted.map(\.title), ["Subspaces"])
        await app.shutdown()
    }

    func testABoardFromElevenAnswersAgoStaysAlsoAcrossARestart() async throws {
        let first = try await app(keeps: true)
        try await draw(first, "What are subspaces?", ShelfFixture.tree)
        for number in 1 ..< Conversation.limit { try await say(first, number) }
        let app = try await restart(first)
        XCTAssertEqual(app.shelf.forgettable.deleted.count, 1, "ten answers are remembered")
        try await say(app, 10)
        XCTAssertEqual(app.shelf.forgettable.deleted, [], "and this is the eleventh")
        await app.shutdown()
    }

    private func say(_ app: AppState, _ number: Int) async throws {
        script("Answer \(number).")
        try await ask(app, "Question \(number)")
    }

    // MARK: - Forget conversation says it, and can be undone

    func testForgettingSaysHowManyQuestionsGoAndPutsThemBack() async throws {
        let first = try await app(keeps: true)
        script("Up here.", "Down there.")
        try await ask(first, "Where is Save?")
        try await ask(first, "Where is Open?")
        try await draw(first, "What are subspaces?", ShelfFixture.tree)
        let before = first.diary.book.entries
        XCTAssertEqual(first.diary.forgettable, 3)
        first.isPanelOpen = true
        first.clearHistory()
        XCTAssertEqual(first.diary.book.entries, [])
        XCTAssertEqual(ForgottenBoards(first.shelf, first.diary)?.summary, "1 board and 3 questions deleted.")
        await first.diary.settle()
        XCTAssertEqual(try files(), [], "they are gone from the disk at once")
        first.shelf.undoForgetting()
        first.diary.undoForgetting()
        XCTAssertNil(ForgottenBoards(first.shelf, first.diary))
        XCTAssertEqual(first.diary.book.entries, before)
        XCTAssertEqual(first.diary.forgettable, 0, "they are a list, and no conversation any more")
        XCTAssertFalse(first.hasMemory)
        let app = try await restart(first)
        XCTAssertEqual(app.diary.book.entries, before)
        XCTAssertFalse(app.hasMemory)
        XCTAssertEqual(app.shelf.forgettable.deleted, [])
        await app.shutdown()
    }

    func testTheQuestionUnderWayIsCounted() async throws {
        let app = try await app(keeps: true)
        answerSlowly()
        app.ask("How does it work?")
        try await eventually("it talks") { heard.all.contains("First this.") }
        XCTAssertEqual(app.diary.forgettable, 1)
        app.clearHistory()
        XCTAssertEqual(app.diary.forgotten.map(\.question), ["How does it work?"])
        await app.shutdown()
    }

    func testTheUndoEndsWithThePanel() async throws {
        let app = try await app(keeps: true)
        script("Up here.")
        try await ask(app, "Where is Save?")
        app.isPanelOpen = true
        app.clearHistory()
        XCTAssertEqual(ForgottenBoards(app.shelf, app.diary)?.summary, "1 question deleted.")
        app.isPanelOpen = false
        XCTAssertEqual(app.diary.forgotten, [])
        app.diary.undoForgetting()
        XCTAssertEqual(app.diary.book.entries, [])
        await app.shutdown()
    }

    func testWithTheSwitchOffForgettingSaysNothingOfQuestions() async throws {
        let app = try await app(keeps: false)
        script("Up here.")
        try await ask(app, "Where is Save?")
        XCTAssertEqual(app.diary.forgettable, 0)
        app.clearHistory()
        XCTAssertNil(ForgottenBoards(app.shelf, app.diary))
        await app.shutdown()
    }

    func testTheWordsFitWhatGoes() {
        let board = ShelfEntry(title: "A", kind: "flow", date: .now, lines: [])
        func forgotten(_ deleted: Int, _ reverted: Int, _ questions: Int) -> ForgottenBoards {
            ForgottenBoards(deleted: Array(repeating: board, count: deleted), reverted: Array(repeating: board, count: reverted), questions: questions)
        }
        let some = [forgotten(0, 0, 7), forgotten(3, 0, 1), forgotten(0, 1, 7), forgotten(3, 1, 7)]
        XCTAssertEqual(some.map(\.shortWarning), [
            "Also deletes 7 questions.", "Also deletes 3 boards and 1 question.", "Also deletes 7 questions and resets 1 older board.",
            "Also deletes 3 boards, 7 questions, resets 1 board.",
        ])
        XCTAssertEqual(some.map(\.warning), [
            "Also deletes 7 questions from this conversation.",
            "Also deletes 3 boards and 1 question from this conversation. Pinned, copied and saved boards stay.",
            "Also deletes 7 questions from this conversation and puts 1 older board back as it was. Pinned, copied and saved boards stay.",
            "Also deletes 3 boards and 7 questions from this conversation and puts 1 older board back as it was. Pinned, copied and saved boards stay.",
        ])
        XCTAssertEqual(some.map(\.summary), [
            "7 questions deleted.", "3 boards and 1 question deleted.", "7 questions deleted, 1 older board put back as it was.",
            "3 boards and 7 questions deleted, 1 older board put back as it was.",
        ])
    }

    // MARK: - Nothing came of it

    /// A question that got no answer.
    private func outcomes(of reply: String) async throws -> [String?] {
        let app = try await app(keeps: true)
        StubAPI.answer = [reply]
        app.ask("Where is Save?")
        try await eventually("it failed") { if case .failed = app.phase { true } else { false } }
        defer { StubAPI.reset() }
        await app.shutdown()
        return app.diary.book.entries.map(\.outcome)
    }

    func testAnAnswerWithNothingInItSaysSo() async throws {
        let pointed = try await outcomes(of: "[POINT:none]")
        XCTAssertEqual(pointed, ["No answer came"])
        try FileManager.default.removeItem(at: questionsFolder)
        let drawn = try await outcomes(of: "@circle 1 2 3\n")
        XCTAssertEqual(drawn, ["No answer came"])
    }
}
