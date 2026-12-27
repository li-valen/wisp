import HeadStartCore
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Early questions with the Claude plan. They go to a process of their own, because one that was asked remembers it.
@MainActor
final class EarlyPlanTests: EarlyTestCase {
    private func planApp(_ words: String = "where do I find the chart button", says reply: String, isOn: Bool = true) async throws -> AppState {
        try Data(#"{"loggedIn": true, "authMethod": "claude.ai"}"#.utf8).write(to: config.appending(path: "auth.json"))
        try setMode("say", to: reply.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " "))
        let app = try app(words, via: .plan, isOn: isOn)
        app.connector.checkPlan()
        await app.connector.finishPlanCheck()
        XCTAssertEqual(app.connection.plan, .ready)
        return app
    }

    private func conversations() throws -> [pid_t] { try launches().filter { ($0.entry["args"] as? [String])?.first == "-p" }.map(\.pid) }

    private func prompt(_ launch: Launch) -> String { (launch.entry["turn"] as? [Any])?.last as? String ?? "" }

    func testAnEarlyAnswerIsUsedAndItsProcessGoesOnWithTheConversation() async throws {
        let app = try await planApp(says: "In the toolbar.")
        try await hold(app, for: 2200) {
            XCTAssertEqual(try turns().count, 1, "It was asked before the keys were let go")
            XCTAssertEqual(heard.all, [])
            XCTAssertFalse(app.hasMemory)
        }
        XCTAssertEqual(try turns().count, 1)
        XCTAssertEqual(app.lastReply, "In the toolbar.")
        XCTAssertEqual(app.headStart.record.right, 1)
        let (first, scout) = (try conversations()[0], try turns()[0].pid)
        XCTAssertNotEqual(first, scout)
        try await eventually("the one that was not needed has quit") { !isAlive(first) }

        app.ask("And the other one?")
        try await finish(app)
        XCTAssertEqual(try turns().map(\.pid), [scout, scout])
        XCTAssertFalse(prompt(try turns()[1]).contains("In the toolbar."), "The process knows what it said")
        await app.shutdown()
    }

    /// The process with the conversation never hears of it: it does not have to wind anything down, and has nothing to forget.
    func testAWrongEarlyQuestionLeavesTheConversationAlone() async throws {
        let app = try await planApp(says: "In the toolbar.")
        app.ask("Where is Save?")
        try await finish(app)
        let keeper = try turns()[0].pid
        try setMode("say", to: "Too early. " + String(repeating: "word ", count: 2000))
        var early: pid_t = 0
        try await hold(app, for: 2200) {
            XCTAssertEqual(try turns().count, 2)
            early = try turns()[1].pid
            try setMode("say", to: "The blue one.")
            mac.front = "2/9"
        }
        XCTAssertNotEqual(early, keeper)
        let last = try XCTUnwrap(try turns().last)
        XCTAssertEqual(app.lastReply, "The blue one.")
        XCTAssertFalse(app.conversation.exchanges.contains { $0.assistant.contains("Too early") })
        // The question after the release may go out early as well, and then it is the one that goes on.
        XCTAssertNotEqual(last.pid, early)
        try await eventually("the one that was asked in vain has quit") { !isAlive(early) }
        await app.shutdown()
    }

    /// With the words that turned out to be others, nothing is asked twice, and the real question does not wait for the wrong one.
    func testTheRealQuestionDoesNotWaitForAWrongOne() async throws {
        let app = try await planApp("do delete the draft I wrote", says: String(repeating: "word ", count: 4000))
        ears.script.finalText = "Don't delete the draft I wrote."
        ears.script.finalLag = .milliseconds(20)
        app.beginListening()
        try await pass(2200)
        XCTAssertEqual(try turns().count, 1)
        let keeper = try conversations()[0]
        ears.recognitions.first?.endAudio()
        try await pass(100)
        try setMode("say", to: "All right, it stays.")
        var asked: ContinuousClock.Instant?, transcript: ContinuousClock.Instant?
        app.onMilestone = { milestone in
            if milestone == .transcript { transcript = .now }
            if milestone == .asked { asked = .now }
        }
        app.finishListening()
        try await finish(app)
        XCTAssertEqual(app.lastReply, "All right, it stays.")
        XCTAssertEqual(try turns().last?.pid, keeper, "The one that was ready all the time")
        let wait = try XCTUnwrap(transcript).duration(to: try XCTUnwrap(asked))
        XCTAssertLessThan(wait, .milliseconds(300), "Winding down the wrong one would take up to 400 ms here, and a new process longer")
        await app.shutdown()
    }

    /// An early question uses up the process that was standing by. The next hold may be short, so another one is made ready at once.
    func testAfterAnEarlyAnswerTheNextProcessIsReadyBeforeTheNextHold() async throws {
        let app = try await planApp(says: "In the toolbar.")
        try await hold(app, for: 2200)
        XCTAssertEqual(app.headStart.record.right, 1)
        let used = try turns()[0].pid
        try await eventually("another one is ready") { try conversations().filter(isAlive).contains { $0 != used } }
        XCTAssertEqual(try conversations().count, 3, "the first one, the one that answered, and the next")
        XCTAssertEqual(try turns().count, 1)
        await app.shutdown()
        XCTAssertEqual(try conversations().filter(isAlive), [])
    }

    func testAQuickTapStartsNoSecondProcess() async throws {
        let app = try await planApp(says: "Yes.")
        app.beginListening()
        try await pass(250)
        app.finishListening()
        try await pass(400)
        XCTAssertEqual(try conversations().count, 1)
        await app.shutdown()
    }

    func testSwitchedOffThereIsOnlyOneProcess() async throws {
        let app = try await planApp(says: "Yes.", isOn: false)
        try await hold(app, for: 1800) { XCTAssertEqual(try turns().count, 0) }
        XCTAssertEqual(try conversations().count, 1)
        XCTAssertEqual(try turns().count, 1)
        await app.shutdown()
    }

    /// One that was started and not needed waits for the next hold. Tidying up after the tests notices whatever is left.
    func testAProcessThatWasNotNeededIsKeptAndEndsWithWisp() async throws {
        let app = try await planApp("what is this", says: "A button.")
        for _ in 0 ..< 2 { try await hold(app, for: 900) }
        XCTAssertEqual(try conversations().count, 2)
        await app.shutdown()
        XCTAssertEqual(try conversations().filter(isAlive), [])
    }

    func testSwitchingToTheKeyEndsBoth() async throws {
        let app = try await planApp("what is this", says: "A button.")
        try await hold(app, for: 900)
        XCTAssertEqual(try conversations().count, 2)
        app.use(.apiKey)
        try await eventually("both have quit") { try conversations().filter(isAlive).isEmpty }
        await app.shutdown()
    }

    /// Steps of an answer that came early go on with the process that saw the pictures.
    func testATaskThatWasAskedEarlyGoesOnWithItsProcess() async throws {
        let app = try await planApp("make a new message in Mail", says: "Sure.\n@do key cmd+n\n")
        try await hold(app, for: 2200) {
            XCTAssertEqual(try turns().count, 1)
            XCTAssertEqual(hands.performed, [])
            try setMode("say", to: "It is there.")
        }
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertEqual(Set(try turns().map(\.pid)).count, 1)
        XCTAssertEqual(try turns().count, 2)
        XCTAssertEqual(app.lastReply, "Sure. It is there.")
        await app.shutdown()
    }
}
