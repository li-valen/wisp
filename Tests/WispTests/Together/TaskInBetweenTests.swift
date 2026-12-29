import HeadStartCore
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// What a task keeps while something small is done beside it: that it waits for the person, the question that it has asked, and its connection.
@MainActor
final class TaskInBetweenTests: HandsTestCase {
    private static let waits = "I need your mouse and keyboard for a second."

    private func opened(_ hands: NotedHands, asking: (@MainActor () async -> Bool)? = nil) throws -> AppState {
        var script = EarlyTestCase.script("")
        script.finalText = ""
        let app = try app(hands, hearing: script, asking: asking)
        app.defaults.set(true, forKey: AppState.stopHintKey)
        app.instant.knob = SoundKnob(level: { SoundLevel(volume: 0.5, isMuted: false) }, turn: { _ in true })
        return app
    }

    /// It says so again once the news could be read.
    func testItStillWaitsForTheirHandsAndSaysSo() async throws {
        answer("Sure.\n@do key cmd+n\n@do done \"There.\"")
        let hands = TwoApps(), app = try opened(hands)
        hands.needsHands(10_000)
        app.ask("Make a new message")
        try await eventually("Claude was asked about Mail") { StubAPI.questions.count == 1 }
        hands.personGoes(to: TwoApps.list)
        let writer = Task {
            while !Task.isCancelled {
                hands.personTypes()
                try await Task.sleep(for: .milliseconds(200))
            }
        }
        try await eventually("it says what it waits for", within: 8) { app.notice == Self.waits }
        app.ask("volume 40")
        try await eventually("that was done") { app.notice == "Volume 40%" }
        XCTAssertTrue(app.isActing)
        try await Task.sleep(for: .seconds(2))
        XCTAssertEqual(app.notice, "Volume 40%", "Nobody reads faster than that")
        try await eventually("it says it again") { app.notice == Self.waits }
        XCTAssertTrue(app.isWaitNoticeShown)
        writer.cancel()
        hands.needsHands(0)
        try await finish(app)
        XCTAssertEqual(app.lastReply, "Sure. There.")
        await app.shutdown()
    }

    /// Yes and no are clicks. Another question would take its place, and that would be a no.
    func testTheQuestionOfATaskStaysOpen() async throws {
        answer(Self.answerToSend)
        var isOpen = true
        let hands = NotedHands(), app = try opened(hands, asking: {
            while isOpen { try? await Task.sleep(for: .milliseconds(10)) }
            return true
        })
        app.ask("Send it")
        try await eventually("it asks") { self.questions.count == 1 }
        app.ask("yes")
        try await eventually("they are told") { app.notice == AppState.wordsForYes }
        app.ask("click")
        try await eventually("a click on nothing") { app.notice == AppState.wordsWithoutPointer }
        app.ask("volume 40")
        try await eventually("that is done") { app.notice == "Volume 40%" }
        app.ask("press return")
        try await eventually("that would ask as well") { app.notice == "Okay, I left it." }
        XCTAssertEqual(questions.count, 1)
        XCTAssertTrue(app.isActing)
        isOpen = false
        try await finish(app)
        XCTAssertEqual(app.lastReply, "Sent.")
        await app.shutdown()
    }

    /// Those of the task know its window, its numbers and what it watches for.
    func testACommandBesideATaskHasHandsOfItsOwn() async throws {
        answer("Sure.\n@do key a\n@do wait 9\n@do done \"Typed.\"")
        let hands = [NotedHands(), NotedHands()]
        var count = 0
        let app = try app(hands[0], tools: {
            count += 1
            return hands[min(count, 2) - 1].tools
        })
        app.ask("press command B")
        try await eventually("without a task it has those that there are") { hands[0].performed.count == 1 && app.phase == .idle }
        app.ask("Type")
        try await eventually("it acts") { hands[0].performed.count == 2 }
        app.ask("press command B")
        try await eventually("that was done") { hands[1].performed.count == 1 && app.paused == nil }
        XCTAssertEqual(hands[0].performed.count, 2)
        XCTAssertEqual(hands[0].doneForThem, [.shortcut])
        app.cancel()
        await app.shutdown()
    }

    /// The hands of the task must not send it back, and "stop" is about both.
    func testWhatTheyOpenMayComeAndStopEndsThatToo() async throws {
        answer("Sure.\n@do key a\n@do wait 9\n@do done \"Typed.\"")
        let hands = TwoApps(), app = try opened(hands)
        app.ask("Type")
        try await eventually("it acts") { hands.performed.count == 1 }
        hands.slows = { if case .open = $0 { .seconds(5) } else { .zero } }
        app.ask("open github.com")
        try await eventually("that opens") { hands.performed.count == 2 }
        XCTAssertGreaterThan(hands.stays, 0)
        XCTAssertTrue(app.isActing)
        app.ask("stop")
        XCTAssertFalse(app.isActing)
        XCTAssertEqual(hands.dropped, 2, "Those of the task, and those that have opened it")
        await app.shutdown()
    }

    /// The keys go down in the very moment in which it wants to begin.
    func testATapInTheFirstMomentOfATaskLeavesItAlone() async throws {
        (StubAPI.answer, StubAPI.pace) = (["Sure. ", "\(StepMark.ofThisLaunch.text) key a\n", "\(StepMark.ofThisLaunch.text) done \"Typed.\"\n"], 0.15)
        for time in [Duration.milliseconds(200), .milliseconds(600)] {
            let hands = NotedHands(), app = try opened(hands)
            app.ask("Type")
            try await eventually("it talks") { app.phase == .speaking }
            app.beginListening()
            try await Task.sleep(for: time)
            XCTAssertEqual(hands.performed, [], "Nothing begins while the keys are down")
            app.abandonListening()
            try await finish(app)
            XCTAssertEqual(hands.performed.count, 1)
            XCTAssertEqual(app.lastReply, "Sure. Typed.")
            await app.shutdown()
        }
    }

    /// The process of the plan has the pictures of the task. A hold must not replace it.
    func testAHoldLeavesTheConnectionOfATaskAlone() async throws {
        let hands = NotedHands()
        hands.slows = { _ in .seconds(20) }
        answer("Sure.\n@do key a\n")
        let app = try opened(hands)
        app.ask("Type")
        try await eventually("it acts") { hands.performed.count == 1 }
        app.model = .opus
        let before = StubAPI.requests.count
        app.beginListening()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(StubAPI.requests.count, before)
        app.abandonListening()
        app.cancel()
        await app.shutdown()
    }
}

/// With a head start.
@MainActor
final class EarlyTaskTests: EarlyTestCase {
    /// What becomes of the words is only known once all of them are there. An app that they name comes forward as ever.
    func testNothingGoesToClaudeEarlyWhileATaskGoesOn() async throws {
        for (words, isQuestion) in [("where do I find the chart button", true), ("open Notes", false)] {
            hands = NotedHands()
            (mac.apps, mac.opened) = ([AppName(name: "Notes", isRunning: true)], [])
            StubAPI.reset()
            StubAPI.script([["Sure.\n\(StepMark.ofThisLaunch.text) key a\n\(StepMark.ofThisLaunch.text) wait 9\n\(StepMark.ofThisLaunch.text) key b\n"], ["Up here."]])
            let app = try app(words), hands = hands
            app.ask("Type")
            try await eventually("it acts") { hands.performed.count == 1 }
            app.beginListening()
            try await pass(Self.longHold)
            XCTAssertEqual(StubAPI.questions.count, 1, words)
            XCTAssertEqual(mac.opened, isQuestion ? [] : ["Notes"])
            XCTAssertTrue(app.isActing)
            app.finishListening()
            if isQuestion {
                try await finish(app)
                XCTAssertEqual(app.lastReply, "Sure. Up here.", "It is one answer with the task")
            } else {
                try await eventually("that was opened") { hands.performed.count == 2 }
                XCTAssertTrue(app.isActing)
                app.cancel()
            }
            await app.shutdown()
        }
    }
}
