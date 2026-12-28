import WispCore
import XCTest
@testable import Wisp

/// Wisp is quit and started again, and what is forgotten stays forgotten.
@MainActor
final class DiaryRestartTests: DiaryTestCase {
    func testAfterARestartTheConversationGoesOn() async throws {
        let first = try await app(keeps: true)
        answer("In the File menu.", "Command and S.")
        try await ask(first, "Where is Save?")
        let app = try await restart(first)
        XCTAssertTrue(app.hasMemory, "Forget conversation is offered")
        XCTAssertEqual(app.lastReply, "In the File menu.")
        XCTAssertEqual(app.phase, .idle)
        try await ask(app, "And its shortcut?")
        XCTAssertEqual(try sent(1).earlier, ["Where is Save?", "In the File menu."])
        XCTAssertEqual(app.diary.book.entries.map(\.question), ["Where is Save?", "And its shortcut?"])
        await app.shutdown()
    }

    /// The process of the plan knows nothing of an earlier Wisp, so it gets the conversation as text.
    func testTheProcessOfThePlanGetsItToo() async throws {
        try write([Self.entry("Where is Save?", "In the File menu.", hoursAgo: 2)])
        let app = try await app(keeps: true)
        app.use(.plan)
        try setMode("say", to: "Command and S.")
        try await ask(app, "And its shortcut?")
        let question = try XCTUnwrap(try questions().last)
        let text = question.compactMap { $0 as? String }.joined(separator: "\n")
        XCTAssertTrue(text.contains("In the File menu."), text)
        await app.shutdown()
    }

    func testYesterdaysConversationIsOnlyAList() async throws {
        try write([Self.entry("Old?", hoursAgo: 25)])
        let app = try await app(keeps: true)
        XCTAssertFalse(app.hasMemory)
        XCTAssertEqual(app.lastReply, "")
        XCTAssertEqual(app.diary.book.entries.count, 1)
        answer("It is new.", "Yes.")
        try await ask(app, "What is this?")
        XCTAssertEqual(try sent(0).earlier, [])
        let next = try await restart(app)
        XCTAssertEqual(next.conversation.exchanges.map(\.user), ["What is this?"], "the old one does not come back with the new one")
        await next.shutdown()
    }

    /// "Go on" after a restart: Claude would think that all of it was done.
    func testClaudeStillHearsWhereATaskWasStopped() async throws {
        let first = try await app(keeps: true)
        answer(Self.answerToSend, "Which one?", "The blue one.")
        try await ask(first, "Send this to Anna")
        let app = try await restart(first)
        try await ask(app, "Did it go out?")
        let prompt = try sent(1).prompt
        XCTAssertTrue(prompt.contains("they said no to a step"), prompt)
        let last = try await restart(app)
        try await ask(last, "Which one is new?")
        XCTAssertFalse(try sent(2).prompt.contains("they said no"), "it was told once")
        await last.shutdown()
    }

    func testForgettingTakesItsQuestionsAlong() async throws {
        try write((0 ..< 12).map { Self.entry("Q\($0)", hoursAgo: 12 - Double($0)) })
        let first = try await app(keeps: true)
        XCTAssertEqual(first.conversation.exchanges.map(\.user), (2 ..< 12).map { "Q\($0)" })
        first.clearHistory()
        XCTAssertFalse(first.hasMemory)
        XCTAssertEqual(first.diary.book.entries.map(\.question), ["Q0", "Q1"], "the conversation is the last ten answers, as for boards")
        let text = try await file(first)
        XCTAssertFalse(text.contains("\"Q2\""), text)
        let app = try await restart(first)
        XCTAssertFalse(app.hasMemory, "what is left is only a list")
        app.clearHistory()
        XCTAssertEqual(app.diary.book.entries.count, 2)
        await app.shutdown()
    }

    func testForgettingWhileAnAnswerComesTakesThatAlong() async throws {
        let app = try await app(keeps: true)
        answerSlowly()
        app.ask("How does it work?")
        try await eventually("it talks") { heard.all.contains("First this.") }
        app.clearHistory()
        XCTAssertEqual(app.diary.book.entries, [])
        await app.shutdown()
        XCTAssertEqual(try files(), [], "an empty list needs no file")
    }

    func testQuittingInTheMiddleKeepsWhatWasHeard() async throws {
        let app = try await app(keeps: true)
        answerSlowly()
        app.ask("How does it work?")
        try await eventually("it talks") { heard.all.contains("First this.") }
        await app.shutdown()
        let text = try await file(app)
        XCTAssertTrue(text.contains("First this."), text)
    }
}
