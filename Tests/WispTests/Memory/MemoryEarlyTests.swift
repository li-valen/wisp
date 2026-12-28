import WispCore
import XCTest
@testable import Wisp

/// What is remembered and the head start: the early question has the same facts and notes as the real one, and a sentence for the memory
/// never goes out at all. With the plan, only a change starts another process.
@MainActor
final class MemoryEarlyTests: EarlyTestCase {
    private static let mail = KnownApp(name: "Mail", bundleID: "com.apple.mail")
    private static let note = "- I sign with Best, Sam"
    private var front: KnownApp? = mail

    override func setUp() async throws {
        try await super.setUp()
        memory = Memory(apps: { [weak self] in AppNames(named: { $0.lowercased() == "mail" ? Self.mail : nil }, inFront: { self?.front }) })
    }

    private func fill() throws {
        try memory.keep("Answer in short sentences", in: nil)
        try memory.keep("I sign with Best, Sam", in: Self.mail)
    }

    // MARK: - The same question

    func testTheEarlyQuestionHasTheFactsAndTheNotes() async throws {
        try fill()
        var questions: [Sent] = []
        for isOn in [true, false] {
            forgetQuestions()
            let app = try app("where do I find the chart button", isOn: isOn)
            try await hold(app) { XCTAssertEqual(StubAPI.questions.count, isOn ? 1 : 0) }
            XCTAssertEqual(StubAPI.questions.count, 1, isOn ? "the early one counts" : "once")
            questions += [try sent(0)]
            await app.shutdown()
        }
        XCTAssertTrue(questions[0].prompt.contains(Self.note), questions[0].prompt)
        XCTAssertTrue(questions[0].system.hasSuffix("\n- Answer in short sentences"))
        XCTAssertEqual(questions[0].prompt, questions[1].prompt.trimmingCharacters(in: ["?"]))
        XCTAssertEqual(questions[0].system, questions[1].system)
    }

    private func assertAskedAnew(because change: String, line: UInt = #line, _ makeChange: (AppState) throws -> Void) async throws {
        forgetQuestions()
        let app = try app("where do I find the chart button")
        answer("Too early.", "Just right.")
        let said = heard.all.count
        try await hold(app) {
            XCTAssertEqual(StubAPI.questions.count, 1, change, line: line)
            try makeChange(app)
        }
        XCTAssertEqual(StubAPI.questions.count, 2, change, line: line)
        XCTAssertEqual(Array(heard.all.dropFirst(said)), ["Just right."], change, line: line)
        await app.shutdown()
    }

    func testItIsThrownAwayWhenSomethingOfItChanges() async throws {
        try fill()
        try await assertAskedAnew(because: "another app is in front") { _ in (front, mac.front) = (nil, "2/9") }
        XCTAssertFalse(try sent(1).prompt.contains(Self.note))
        front = Self.mail
        try await assertAskedAnew(because: "a note was forgotten") { $0.toggleMemory(.note("I sign with Best, Sam", app: "Mail")) }
        XCTAssertFalse(try sent(1).prompt.contains(Self.note))
        try await assertAskedAnew(because: "a fact was forgotten") { $0.toggleMemory(.fact("Answer in short sentences")) }
        XCTAssertFalse(try sent(1).system.contains("Answer in short sentences"))
    }

    // MARK: - Never early

    func testWhatIsForTheMemoryNeverGoesOut() async throws {
        try fill()
        for (words, facts) in [
            ("remember that I use Arc", ["Answer in short sentences", "I use Arc"]), ("what do you know about me", ["Answer in short sentences", "I use Arc"]),
            ("in Mail remember that I like tabs", ["Answer in short sentences", "I use Arc"]), ("forget that I use Arc", ["Answer in short sentences"]),
            ("remember the wifi password is hunter2", ["Answer in short sentences"]), ("stop answering in short sentences", []),
        ] {
            forgetQuestions()
            let (app, pictures) = (try app(words), mac.picturesTaken)
            try await hold(app) {
                XCTAssertEqual(StubAPI.questions.count, 0, words)
                XCTAssertEqual(mac.picturesTaken, pictures, "\(words): not even a picture")
            }
            XCTAssertEqual(StubAPI.questions.count, 0, words)
            XCTAssertEqual(memory.kept.facts, facts, words)
            await app.shutdown()
        }
        XCTAssertEqual(memory.kept.apps.first?.notes.count, 2)
    }

    /// They only sound like the beginning of a wish, and are asked before the keys are up like any other.
    func testAnEverydayQuestionGoesOutEarly() async throws {
        for words in ["talk me through this proof step by step", "answer in one sentence what this page says"] {
            forgetQuestions()
            let app = try app(words)
            try await hold(app) { XCTAssertEqual(StubAPI.questions.count, 1, words) }
            XCTAssertEqual(StubAPI.questions.count, 1, "\(words): the early one counts")
            await app.shutdown()
        }
        XCTAssertTrue(memory.kept.isEmpty)
    }

    /// Nobody waits for the end of this, so it has gone out. Nothing is heard of that.
    func testAWishAtTheEndDropsTheEarlyQuestion() async throws {
        let app = try app("answer in French from now on"), said = heard.all.count
        answer("Oui.")
        try await hold(app)
        XCTAssertEqual(Array(heard.all.dropFirst(said)), ["Okay, I'll answer in French."])
        XCTAssertEqual(memory.kept.facts, ["Answer in French"])
        XCTAssertTrue(app.conversation.exchanges.isEmpty)
        await app.shutdown()
    }

    // MARK: - The plan's process

    private func conversations() throws -> [Launch] { try launches().filter { ($0.entry["args"] as? [String])?.first == "-p" } }

    func testOnlyAChangeStartsAnotherProcess() async throws {
        try Data(#"{"loggedIn": true, "authMethod": "claude.ai"}"#.utf8).write(to: config.appending(path: "auth.json"))
        try setMode("say", to: "In the toolbar.")
        let app = try app(via: .plan, isOn: false)
        app.connector.checkPlan()
        await app.connector.finishPlanCheck()
        for question in ["Where is Save?", "And the other one?"] {
            app.ask(question)
            try await finish(app)
        }
        XCTAssertEqual(try conversations().count, 1)

        app.ask("Remember that I use Arc")
        try await finish(app)
        try await eventually("a new one is ready before anybody asks") { try conversations().count == 2 }
        XCTAssertTrue((try conversations()[1].entry["args"] as? [String])?.contains { $0.hasSuffix("\n- I use Arc") } ?? false)
        front = nil
        for question in ["Where is Save?", "And the other one?"] {
            app.ask(question)
            try await finish(app)
        }
        XCTAssertEqual(try conversations().count, 2, "The same instructions, the same process")
        XCTAssertEqual(Set(try turns().suffix(2).map(\.pid)), [try conversations()[1].pid])
        await app.shutdown()
    }
}
