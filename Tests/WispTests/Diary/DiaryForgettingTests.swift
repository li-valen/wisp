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
