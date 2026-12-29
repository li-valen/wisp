import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// "No, the other one", "also add Sam", "what does kernel mean?" in the middle of a task: the task goes on, and Claude hears it with the next look.
@MainActor
final class MeanwhileTests: DiaryTestCase {
    private var hands = NotedHands()
    private static let first = "Sure.\n" + (1 ... 20).map { "@do type \"Line \($0).\"\n" }.joined() + "@do done \"It is all there.\""

    /// Wisp writes one line after the other.
    /// - Parameter words: What is heard when the keys are held.
    private func working(hearing words: String = "", then more: String..., before: String? = nil) async throws -> AppState {
        StubAPI.reset()
        hands = NotedHands()
        var heard = EarlyTestCase.script(words)
        heard.finalText = words
        let app = try await app(hands, keeps: true, hearing: heard)
        app.defaults.set(true, forKey: AppState.stopHintKey)
        app.defaults.set(true, forKey: Switch.speakAnswers.rawValue)
        hands.slows = { if case .type = $0 { .milliseconds(120) } else { .zero } }
        StubAPI.script(([before].compactMap { $0 } + [Self.first] + more).map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
        if before != nil { try await ask(app, "Which one is it?") }
        app.ask("Write it down for Monday")
        try await eventually("it writes") { self.written >= 2 }
        XCTAssertTrue(app.isActing)
        return app
    }

    private var written: Int { hands.performed.count { $0.contains("Line ") } }

    private func say(_ words: String, to app: AppState, isTyped: Bool = false) async throws {
        if isTyped { return app.ask(words) }
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
    }

    private func isOver(_ app: AppState) async throws {
        try await eventually("it is done", within: 15) { app.phase == .idle && !app.isActing }
    }

    private func close(_ app: AppState) async throws {
        await app.shutdown()
        try FileManager.default.removeItem(at: questionsFolder)
    }

    private func lastPrompt() throws -> String { try sent(StubAPI.questions.count - 1).prompt }

    // MARK: - It goes on

    func testACorrectionChangesTheTaskAndDoesNotEndIt() async throws {
        for isTyped in [false, true] {
            let app = try await working(hearing: "Use Tuesday instead", then: "@do type \"Tuesday\"\n@do done \"It is on Tuesday.\"")
            try await say("Use Tuesday instead", to: app, isTyped: isTyped)
            try await eventually("Claude has it") { StubAPI.questions.count == 2 }
            XCTAssertTrue(app.isActing, "typed \(isTyped)")
            XCTAssertNil(app.stoppedLog)
            let before = written
            let prompt = try lastPrompt()
            XCTAssertTrue(prompt.contains("They have just said: \"Use Tuesday instead\""), prompt)
            XCTAssertTrue(prompt.hasPrefix("Steps: 1"), "It is the same task")
            try await isOver(app)
            XCTAssertEqual(written, before, "Nothing more of the first answer is done")
            XCTAssertTrue(hands.performed.contains { $0.contains("Tuesday") })
            XCTAssertEqual(StubAPI.questions.count, 2)
            XCTAssertEqual(app.lastReply, "Sure. It is on Tuesday.")
            XCTAssertNil(app.hands.log.note, "Nothing has ended it")
            XCTAssertNil(app.notice.flatMap { $0.contains("stopped") ? $0 : nil })
            try await close(app)
        }
    }

    /// The question in the list is what they have said in all, and so is what Claude hears with the next one.
    func testTheTalkHasBoth() async throws {
        let app = try await working(then: "@do done \"It is on Tuesday.\"", "The red one.")
        try await say("Use Tuesday instead", to: app, isTyped: true)
        try await isOver(app)
        let both = "Write it down for Monday\nUse Tuesday instead"
        XCTAssertEqual(app.conversation.exchanges, [Exchange(user: both, assistant: "Sure. It is on Tuesday.")])
        XCTAssertEqual(app.lastQuestion, both)
        XCTAssertEqual(app.diary.book.entries.map(\.question), [both])
        XCTAssertEqual(app.diary.book.entries.last?.ending, .answered)
        try await close(app)
    }

    /// The answer to it is heard, and the task goes on.
    func testAQuestionInBetweenIsAnswered() async throws {
        let app = try await working(hearing: "What does kernel mean?", then: "The core of a system.\n@do type \"Line 21.\"\n@do done \"All there.\"")
        try await say("What does kernel mean?", to: app)
        try await isOver(app)
        XCTAssertEqual(heard.all, ["Sure.", "The core of a system.", "All there."])
        XCTAssertTrue(hands.performed.contains { $0.contains("Line 21") })
        try await close(app)
    }

    /// Twice, and the second time while Claude has only begun with the first.
    func testOneAfterTheOther() async throws {
        let app = try await working(then: "@do key tab\n@do wait 10\n", "@do done \"Both are in.\"")
        try await say("Also add Sam", to: app, isTyped: true)
        try await eventually("it has begun with that") { StubAPI.questions.count == 2 && app.hands.log.said == nil }
        try await say("And Kim", to: app, isTyped: true)
        try await isOver(app)
        XCTAssertEqual(StubAPI.questions.count, 3)
        XCTAssertTrue(try lastPrompt().contains("\"And Kim\""))
        XCTAssertFalse(try lastPrompt().contains("\"Also add Sam\""), "Claude has that already")
        XCTAssertEqual(app.lastReply, "Sure. Both are in.")
        try await close(app)
    }

    /// They talk over it, so it is quiet, and what was left of the sentence never comes.
    func testTheVoiceStopsWithTheReplyBefore() async throws {
        let app = try await working(then: "Okay, Tuesday.\n@do done \"It is on Tuesday.\"")
        try await say("Use Tuesday instead", to: app, isTyped: true)
        try await isOver(app)
        XCTAssertEqual(heard.all.last, "It is on Tuesday.")
        XCTAssertFalse(heard.all.contains("It is all there."))
        try await close(app)
    }

    // MARK: - Asked about a step

    func testAQuestionBeforeAStepGoesAndIsNoNo() async throws {
        let app = try await asking(then: "To Anna, then.\n@do done \"I left it.\"")
        app.ask("No, to Anna")
        try await isOver(app)
        let prompt = try lastPrompt()
        XCTAssertTrue(prompt.hasPrefix("Steps: 1 failed (not done: Wisp asked them about it"), prompt)
        XCTAssertNil(app.hands.log.openQuestion)
        XCTAssertFalse(app.hands.log.trace.diarySteps.contains { $0.state == .refused }, "\(app.hands.log.trace.diarySteps)")
        XCTAssertEqual(hands.performed, [])
        XCTAssertEqual(app.lastReply, "To Anna, then. I left it.")
        await app.shutdown()
    }

    /// Only a click says yes.
    func testAYesIsStillAClick() async throws {
        let app = try await asking(then: "Nobody asks this.")
        app.ask("Yes, go on")
        try await eventually("it says so") { app.notice == AppState.wordsForYes }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNotNil(app.hands.log.openQuestion)
        XCTAssertEqual(StubAPI.questions.count, 1)
        app.cancel()
        await app.shutdown()
    }

    private func asking(then reply: String) async throws -> AppState {
        StubAPI.reset()
        hands = NotedHands()
        let app = try app(hands, asking: {
            do { try await Task.sleep(for: .seconds(60)) } catch { return false }  // the question was taken away
            return true
        })
        app.defaults.set(true, forKey: AppState.stopHintKey)
        script("@do click e1 sends\n@do done \"Sent.\"", reply)
        app.ask("Send it")
        try await eventually("it asks") { app.hands.log.openQuestion != nil }
        return app
    }

    // MARK: - What is a question of its own

    /// They need pictures and rules of their own, and nothing may be clicked for them.
    func testAProofAndLaTeXEndTheTask() async throws {
        for words in ["Check my proof", "Give me the LaTeX for this"] {
            let app = try await working(then: "It holds.")
            app.ask(words)
            try await eventually("Claude was asked \(words)") { StubAPI.questions.count == 2 }
            XCTAssertFalse(app.isActing, words)
            XCTAssertFalse(try lastPrompt().contains("They have just said"), words)
            try await finish(app)
            try await close(app)
        }
    }

    /// The task was over a moment before.
    func testWordsAfterTheEndAreANewQuestion() async throws {
        let app = try await working(then: "The red one.")
        hands.slows = { _ in .zero }
        try await isOver(app)
        try await ask(app, "Use Tuesday instead")
        XCTAssertFalse(try lastPrompt().contains("They have just said"))
        XCTAssertEqual(app.conversation.exchanges.count, 2)
        try await close(app)
    }

    /// The keys go down while Claude's last line arrives.
    func testStopEndsItStill() async throws {
        let app = try await working(then: "@do type \"Tuesday\"\n@do wait 10\n")
        app.ask("Use Tuesday instead")
        try await eventually("it goes on") { self.hands.performed.contains { $0.contains("Tuesday") } }
        app.ask("Stop")
        XCTAssertFalse(app.isActing)
        XCTAssertEqual(app.phase, .idle)
        XCTAssertEqual(app.notice, "Stopped. Part of it is done.")
        XCTAssertEqual(app.diary.book.entries.last?.ending, .stopped)
        try await close(app)
    }
}
