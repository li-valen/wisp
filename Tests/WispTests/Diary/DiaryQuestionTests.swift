import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// What is kept of a question, however it ends.
@MainActor
final class DiaryQuestionTests: DiaryTestCase {
    private func last(_ app: AppState) throws -> DiaryEntry { try XCTUnwrap(app.diary.book.entries.last) }

    /// docs/privacy.md promises it, and the switch is off until the person turns it on.
    func testWithTheSwitchOffNothingIsKept() async throws {
        let app = try await app()
        XCTAssertFalse(app.diary.isOn)
        answer("Up here.", "@do key cmd+n\n@do done \"There.\"")
        try await ask(app, "Where is Save?")
        try await ask(app, "Make a new message")
        app.clearHistory()
        await app.shutdown()
        XCTAssertEqual(app.diary.book, DiaryBook())
        XCTAssertFalse(FileManager.default.fileExists(atPath: questionsFolder.path), "not even an empty folder")
    }

    /// It is on the way of every question: the keys go down, and what came before ends. After a task of 20 steps, putting it together took 0.16 ms.
    func testWithTheSwitchOffNothingIsPutTogether() async throws {
        let app = try await app()
        for index in 0 ..< DiaryEntry.mostSteps {
            app.hands.log.note(.began(.open("Some application number \(index)"), Aim()))
            app.hands.log.note(.ended(hasWorked: true))
        }
        app.hands.log.end(.stopped(.app))
        XCTAssertNotNil(app.hands.log.note)
        let times = (0 ..< 300).map { _ in ContinuousClock().measure { app.writeDown(nil) } }
        XCTAssertLessThan(times.min() ?? .seconds(1), .microseconds(20))
        await app.shutdown()
    }

    func testAQuestionIsKeptWithItsAnswer() async throws {
        let app = try await app(keeps: true)
        answer("It is up here. It has a disk on it. [POINT:100,100:Save]")
        try await ask(app, "Where is Save?")
        let entry = try last(app)
        XCTAssertEqual(entry.question, "Where is Save?")
        XCTAssertEqual(entry.answer, "It is up here. It has a disk on it.")
        XCTAssertEqual(entry.ending, .answered)
        XCTAssertEqual(entry.date.timeIntervalSinceNow, 0, accuracy: 15)
        let text = try await file(app)
        XCTAssertTrue(text.contains("Where is Save?") && text.contains("It has a disk on it."), text)
        XCTAssertEqual(try files(), ["questions.json"])
        let access = try FileManager.default.attributesOfItem(atPath: questionsFolder.path)[.posixPermissions] as? Int
        XCTAssertEqual(access, 0o700, "nobody else on this Mac can read it")
        XCTAssertEqual(try questionsFolder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true, "what is deleted is gone")
        await app.shutdown()
    }

    func testATaskIsKeptWithItsStepsAndNeverWithWhatWasTyped() async throws {
        let app = try await app(keeps: true)
        answer("Sure, one shopping list.\n@do open \"Notes\"\n@do type \"Oat milk, six eggs\"\n@do done \"Your list says: Oat milk, six eggs\"")
        try await ask(app, "Write down what I need for pancakes")
        let entry = try last(app)
        XCTAssertEqual(entry.steps.map(\.sentence), ["Open “Notes”", "Type 18 characters into “Send”"])
        XCTAssertEqual(entry.outcome, "2 steps")
        XCTAssertEqual(entry.answer?.hasSuffix("Your list says: [18 characters]"), true, entry.answer ?? "")
        let text = try await file(app)
        XCTAssertFalse(text.contains("Oat milk"), text)
        XCTAssertTrue(app.lastReply.contains("Oat milk"), "what was said is only shorter in the list")
        await app.shutdown()
    }

    func testEveryEndIsKept() async throws {
        let app = try await app(keeps: true)
        answer(Self.answerToSend, "@do key cmd+n\n@do done \"There.\"")
        try await ask(app, "Send this to Anna")
        XCTAssertEqual(try last(app).ending, .declined)
        XCTAssertEqual(try last(app).steps.map(\.state), [.refused])
        XCTAssertEqual(app.diary.book.note?.text.contains("they said no to a step"), true)
        try await ask(app, "Make a new message")
        XCTAssertEqual(try last(app).ending, .answered)
        XCTAssertNil(app.diary.book.note, "nothing is left to put right")
        await app.shutdown()
    }

    func testAStoppedTaskSaysHowFarItGot() async throws {
        let hands = NotedHands()
        hands.slows = { if case .type = $0 { .seconds(30) } else { .zero } }
        let app = try await app(hands, keeps: true)
        answer("Sure.\n@do open \"Notes\"\n@do type \"Milk\"\n")
        app.ask("Write a list")
        try await eventually("it types") { hands.performed.count == 2 }
        app.cancel()
        let entry = try last(app)
        XCTAssertEqual(entry.answer, "Sure.")
        XCTAssertEqual(entry.steps.map(\.state), [.done, .cutOff])
        XCTAssertEqual(entry.outcome, "Stopped, 1 step done")
        await app.shutdown()
    }

    func testAQuestionThatIsInterruptedKeepsWhatWasHeard() async throws {
        let app = try await app(keeps: true)
        answerSlowly()
        app.ask("How does it work?")
        try await eventually("it talks") { heard.all.contains("First this.") }
        app.cancel()
        XCTAssertEqual(try last(app).ending, .interrupted)
        XCTAssertEqual(try last(app).answer?.hasPrefix("First this."), true)
        XCTAssertFalse(try last(app).answer?.contains("rest") ?? true)

        (StubAPI.answer, StubAPI.pace) = (["Late."], 5)
        app.ask("And this?")
        try await eventually("it was asked") { StubAPI.questions.count == 2 }
        app.cancel()
        XCTAssertEqual(try last(app).question, "And this?")
        XCTAssertNil(try last(app).answer)
        XCTAssertEqual(app.diary.book.entries.count, 2)
        await app.shutdown()
    }

    /// What was said of a refused answer is taken back, here as well.
    func testAFailureIsKeptOnceWithoutAnAnswer() async throws {
        let app = try await app(keeps: true)
        (StubAPI.answer, StubAPI.stop) = (["Sure, that is ", "easy. "], "refusal")
        app.ask("Where is Save?")
        try await eventually("it failed") { if case .failed = app.phase { true } else { false } }
        app.cancel()
        XCTAssertEqual(app.diary.book.entries.map(\.outcome), ["No answer came"])
        XCTAssertEqual(app.diary.book.entries.map(\.answer), [nil])
        await app.shutdown()
    }

    /// The first hint was heard, and then the rest of the answer is refused. Nothing of it may go to Claude again, also not after a restart.
    func testAnAnswerThatIsRefusedLaterIsTakenBack() async throws {
        let app = try await app(keeps: true)
        app.defaults.set(true, forKey: Switch.hintsFirst.rawValue)
        (StubAPI.answer, StubAPI.stop, StubAPI.pace) = (["What does T do to a sum?\n@hold\n"] + Array(repeating: "Linearity.\n", count: 8), "refusal", 0.5)
        app.ask("How do I do exercise 7?")
        try await eventually("the first hint was written down") { app.diary.book.entries.map(\.answer) == ["What does T do to a sum?"] }
        try await eventually("it was refused", within: 20) { app.tutor.ladder == nil }
        XCTAssertEqual(app.conversation.exchanges, [])
        XCTAssertEqual(app.diary.book.entries.map(\.question), ["How do I do exercise 7?"])
        XCTAssertEqual(app.diary.book.entries.map(\.answer), [nil])
        XCTAssertEqual(app.diary.book.entries.map(\.outcome), ["No answer came"])
        await app.shutdown()
    }

    /// Those are no questions to Claude.
    func testWhatWispAnswersByItselfIsNotKept() async throws {
        let app = try await app(keeps: true)
        app.ask("Show my boards")
        app.ask("Hints first")
        try await finish(app)
        app.ask("   ")
        XCTAssertEqual(app.diary.book.entries, [])
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
        XCTAssertEqual(try files(), [])
    }

    /// A hint that is told later is a part of its answer, as in the conversation.
    func testHintsGrowTheAnswerThatTheyBelongTo() async throws {
        let app = try await app(keeps: true)
        app.defaults.set(true, forKey: Switch.hintsFirst.rawValue)
        StubAPI.answer = ["What does T do to a sum?\n@hold\nLinearity splits the sum.\n@hold\nSo it stays inside.\n"]
        try await ask(app, "How do I do exercise 7?")
        XCTAssertEqual(try last(app).answer, "What does T do to a sum?")
        let text = try await file(app)
        XCTAssertFalse(text.contains("Linearity"), "nothing of what waits is written down")
        app.ask("Another hint")
        try await finish(app)
        XCTAssertEqual(app.diary.book.entries.map(\.answer), app.conversation.exchanges.map(\.assistant))
        XCTAssertEqual(try last(app).answer, "What does T do to a sum? Linearity splits the sum.")
        await app.shutdown()
    }
}
