import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Questions that make Wisp act, from the words to the last step, and questions that do not.
@MainActor
final class HandsQuestionTests: HandsTestCase {
    private static let newMessage = "\(HandCommand.key(KeyChord(.character("n"), .command)))"

    // MARK: - A task

    func testATaskRunsOverTwoTurnsAndIsRemembered() async throws {
        answer("Sure, a new one.\n@do key cmd+n\n", "@do done \"It is there.\"")
        let hands = NotedHands()
        let app = try app(hands)
        var performedAtFirst: [Int] = []
        app.onAct = { performedAtFirst += [hands.performed.count] }
        try await ask(app, "Make a new message")
        XCTAssertEqual(app.lastReply, "Sure, a new one. It is there.")
        XCTAssertEqual(heard.all, ["Sure, a new one.", "It is there."])
        XCTAssertEqual(hands.performed, [Self.newMessage])
        XCTAssertEqual(performedAtFirst, [0], "The panel makes way once, before the first step")
        XCTAssertFalse(app.isActing || app.drawings.isActing)
        XCTAssertEqual(app.conversation.exchanges, [Exchange(user: "Make a new message", assistant: "Sure, a new one. It is there.")])

        XCTAssertEqual(StubAPI.questions.count, 2)
        let (first, second) = (try sent(0), try sent(1))
        XCTAssertTrue(first.prompt.contains("<controls-1>\nApp: Mail, window \"Inbox\"\ne1 button \"Send\"\n</controls-1>"), first.prompt)
        XCTAssertTrue(first.prompt.hasSuffix("\n\nMake a new message"), first.prompt)
        XCTAssertEqual(first.labels.count, 2)
        // The API remembers nothing, so the second question brings what was asked and written.
        XCTAssertEqual(second.earlier, ["Make a new message", "Sure, a new one.\n\(StepMark.ofThisLaunch.text) key cmd+n\n"])
        XCTAssertTrue(second.prompt.hasPrefix("Steps: all done."), second.prompt)
        XCTAssertEqual(second.system, first.system)
        await app.shutdown()
    }

    /// Claude has nothing to add once it sees that all went well. The end of a task is heard all the same.
    func testATaskThatEndsWithoutAWordSaysThatItIsDone() async throws {
        answer("@do key cmd+n\n", " ")
        let hands = NotedHands()
        let app = try app(hands)
        try await ask(app, "Make a new message")
        XCTAssertEqual(hands.performed, [Self.newMessage])
        XCTAssertEqual(heard.all, ["Done."])
        XCTAssertEqual(app.lastReply, "Done.")
        await app.shutdown()
    }

    func testAStepBehindASentenceIsDoneAndNotReadOut() async throws {
        answer("Sure, sending it. @do key cmd+n\n@do done \"It is there.\"")
        let hands = NotedHands()
        let app = try app(hands)
        try await ask(app, "Make a new message")
        XCTAssertEqual(heard.all, ["Sure, sending it.", "It is there."])
        XCTAssertEqual(hands.performed, [Self.newMessage])
        await app.shutdown()
    }

    func testAnswersThatOnlyTalkTouchNothing() async throws {
        StubAPI.answer = ["Write to me ", "@home, or use ", "@do in Ruby. ", "@domain is one, too."]
        let hands = NotedHands()
        let app = try app(hands)
        app.onAct = { XCTFail("The panel stays open") }
        try await ask(app, "How do I do that?")
        XCTAssertEqual(app.lastReply, "Write to me @home, or use @do in Ruby. @domain is one, too.")
        XCTAssertEqual(hands.performed, [])
        XCTAssertNil(hands.watcher.onStop)
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    // MARK: - Risky steps

    func testANoLeavesItAndSaysSo() async throws {
        answer(Self.answerToSend)
        let hands = NotedHands()
        let app = try app(hands)
        try await ask(app, "Send it")
        XCTAssertEqual(app.lastReply, "Okay, I left it and stopped there.")
        XCTAssertEqual(questions, ["“Send” in Mail (Inbox) sends this. Go ahead?"])
        XCTAssertEqual(hands.performed, [])
        XCTAssertFalse(app.isActing)
        await app.shutdown()
    }

    func testAYesGoesOn() async throws {
        answer(Self.answerToSend)
        let hands = NotedHands()
        let app = try app(hands)
        saysYes = true
        try await ask(app, "Send it")
        XCTAssertEqual(app.lastReply, "Sent.")
        XCTAssertEqual([questions.count, hands.performed.count], [1, 1])
        await app.shutdown()
    }

    func testWithTheSwitchOffItJustActs() async throws {
        answer(Self.answerToSend)
        let hands = NotedHands()
        let app = try app(hands)
        XCTAssertTrue(app.asksBeforeRisky, "On at first")
        let before = app.system
        app.defaults.set(false, forKey: Switch.askBeforeRisky.rawValue)
        XCTAssertNotEqual(app.system, before, "Claude marks no steps then")
        try await ask(app, "Send it")
        XCTAssertEqual(app.lastReply, "Sent.")
        XCTAssertEqual([questions.count, hands.performed.count], [0, 1])
        await app.shutdown()
    }

    /// Every test that forgets to say who answers gets a no, and no test can ever open the real window or click.
    func testTheDefaultsNeitherAskNorAct() async throws {
        let senses = Senses()
        let isAllowed = await senses.confirmRisk(RiskQuestion(risk: .pay, app: "Safari", name: "Pay"))
        XCTAssertFalse(isAllowed)
        let tools = try senses.hands()
        XCTAssertThrowsError(try tools.watcher.start { _ in })
        XCTAssertThrowsError(try tools.poster.post(.text("a")))
    }

    /// They click "No" or drag the slip aside, and go on writing: their Return goes to their own window.
    func testAfterAClickOnTheSlipAReturnIsNoAnswer() {
        let window = RiskWindow(RiskQuestionView(text: "Go ahead?") { _ in })
        XCTAssertFalse(window.canBecomeKey || window.canBecomeMain)
        XCTAssertTrue(window.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(window.contentView?.acceptsFirstMouse(for: nil) == true, "the first click counts, although another app is in front")
        XCTAssertTrue(window.isMovableByWindowBackground)
        XCTAssertFalse(window.isVisible)
    }

    // MARK: - Stopping

    func testTheTalkShortcutStopsATaskAtOnce() async throws {
        answer("@do key a\n@do key b\n@do done \"Typed.\"")
        let hands = NotedHands(commandTime: .seconds(30))
        let app = try app(hands)
        app.ask("Type")
        try await eventually("it acts") { hands.performed.count == 1 }
        XCTAssertTrue(app.isActing && app.drawings.isActing)
        app.beginListening()
        XCTAssertFalse(app.isActing || app.drawings.isActing)
        XCTAssertEqual(app.phase, .listening)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertNil(hands.watcher.onStop, "Nobody listens to the mouse any more")
        await app.shutdown()
    }

    /// Until the keys were down for a moment, an answer that talks only pauses. One that begins to act right then ends.
    func testNothingBeginsWhileTheKeysAreDown() async throws {
        (StubAPI.answer, StubAPI.pace) = (["Sure. ", "\(StepMark.ofThisLaunch.text) key a\n"], 0.15)
        let hands = NotedHands()
        let app = try app(hands)
        app.ask("Type")
        try await eventually("it talks") { app.phase == .speaking }
        app.beginListening()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(app.phase, .listening)
        XCTAssertEqual(hands.performed, [])
        XCTAssertFalse(app.isActing)
        app.abandonListening()
        XCTAssertEqual(app.phase, .idle)
        await app.shutdown()
    }

    func testTheMouseAndEscapeStopIt() async throws {
        for (reason, notice) in [(StopReason.mouse, "Stopped, because you used the mouse."), (.escape, "Stopped.")] {
            StubAPI.reset()
            StubAPI.script([["Sure, typing it.\n\(StepMark.ofThisLaunch.text) key a\n\(StepMark.ofThisLaunch.text) key b\n"]])
            let hands = NotedHands(commandTime: .seconds(30))
            let app = try app(hands)
            app.ask("Type")
            try await eventually("it acts") { hands.performed.count == 1 }
            hands.watcher.onStop?(reason)
            try await eventually("it stopped") { app.phase == .idle && app.notice == notice }
            XCTAssertFalse(app.isActing || app.speaker.isSpeaking)
            XCTAssertEqual(hands.performed.count, 1)
            XCTAssertEqual(app.conversation.exchanges.map(\.assistant), ["Sure, typing it."], "What was said is remembered")
            XCTAssertEqual(StubAPI.questions.count, 1)
            await app.shutdown()
        }
    }

    func testThePanelsStopAndANewQuestionStopIt() async throws {
        let hands = NotedHands(commandTime: .seconds(30))
        let app = try app(hands)
        answer("@do key a\n", "@do key b\n", "The blue one.")
        app.ask("Type")
        try await eventually("it acts") { hands.performed.count == 1 }
        app.cancel()
        XCTAssertFalse(app.isActing)
        XCTAssertEqual(app.phase, .idle)
        app.ask("Type again")
        try await eventually("it acts again") { hands.performed.count == 2 }
        try await ask(app, "Which one is new?")
        XCTAssertEqual(app.lastReply, "The blue one.")
        XCTAssertEqual(hands.performed.count, 2)
        await app.shutdown()
    }

    // MARK: - When it does not work

    func testAfterThreeRepliesThatFailedItSaysSo() async throws {
        StubAPI.answer = ["\(StepMark.ofThisLaunch.text) clikc e1\n"]
        let hands = NotedHands()
        let app = try app(hands)
        try await ask(app, "Send it")
        XCTAssertEqual(app.lastReply, "That did not work, so I stopped here.")
        XCTAssertEqual(StubAPI.questions.count, 3)
        XCTAssertEqual(hands.performed, [])
        await app.shutdown()
    }

    func testWithoutAccessibilityItSaysWhatIsMissing() async throws {
        answer("Sure.\n@do key cmd+n\n")
        let app = try app(NotedHands(), tools: { throw AccessError.notAllowed })
        app.ask("Make a new message")
        let reason = "Wisp needs Accessibility permission before it can use your Mac. Allow it in the Wisp panel."
        try await eventually("it said so") { app.phase == .failed(reason) }
        XCTAssertFalse(app.isActing)
        XCTAssertTrue(app.permissions.isWantedForSteps)
        StubAPI.answer = ["The blue one."]
        try await ask(app, "Which one is new?")
        XCTAssertEqual(app.lastReply, "The blue one.", "Questions need no hands")
        await app.shutdown()
    }

    func testAWordyAnswerThatGotTooLongIsHeardToTheEnd() async throws {
        (StubAPI.answer, StubAPI.stop) = (["A long story. It goes on and"], "max_tokens")
        let app = try app(NotedHands())
        try await ask(app, "Tell me a story")
        XCTAssertEqual(heard.all, ["A long story.", "It goes on and"])
        await app.shutdown()
    }

    /// "640 3" may have been going to be 312.
    func testHalfAStepDoesNotRun() async throws {
        (StubAPI.answer, StubAPI.stop) = (["\(StepMark.ofThisLaunch.text) click 640 3"], "max_tokens")
        let hands = NotedHands()
        let app = try app(hands)
        try await ask(app, "Click it")
        XCTAssertEqual(hands.performed, [])
        await app.shutdown()
    }

    // MARK: - Speed

    /// Most questions need no step, so none waits for the list of controls.
    func testAQuestionNeverWaitsForTheList() async throws {
        StubAPI.answer = ["The blue one."]
        let hands = NotedHands(readTime: .seconds(20))
        let app = try app(hands)
        let start = ContinuousClock.now
        try await ask(app, "Which one is new?")
        XCTAssertLessThan(start.duration(to: .now), .seconds(8))
        XCTAssertEqual(hands.reads, 1)
        XCTAssertEqual(try sent(0).prompt, "Which one is new?")
        await app.shutdown()
    }

    /// The list and the pictures are of the moment when the keys went up.
    func testASpokenQuestionBringsTheListOfThatMoment() async throws {
        StubAPI.answer = ["The blue one."]
        let hands = NotedHands()
        let app = try app(hands)
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(hands.reads, 0, "Nothing is read while the keys are down")
        app.finishListening()
        XCTAssertEqual(app.phase, .thinking)
        try await finish(app)
        XCTAssertEqual(hands.reads, 1)
        XCTAssertTrue(try sent(0).prompt.contains("e1 button \"Send\""))
        await app.shutdown()
    }

    // MARK: - What stays the same

    /// A switch in the panel must not give the second half of a task another process.
    func testTheRestOfATaskKeepsItsModelAndItsInstructions() async throws {
        answer("@do key cmd+n\n", "@do done \"It is there.\"")
        let hands = NotedHands(commandTime: .milliseconds(300))
        let app = try app(hands)
        app.ask("Make a new message")
        try await eventually("it acts") { hands.performed.count == 1 }
        app.model = .opus
        app.defaults.set(false, forKey: Switch.askBeforeRisky.rawValue)
        app.defaults.set(false, forKey: Switch.drawings.rawValue)
        try await finish(app)
        XCTAssertEqual(try sent(1).system, try sent(0).system)
        XCTAssertEqual(try sent(1).model, try sent(0).model)
        await app.shutdown()
    }

    func testTheInstructionsAreTheSameForEveryQuestion() async throws {
        let app = try app(NotedHands())
        XCTAssertEqual(app.system, app.system)
        XCTAssertEqual(app.system, VoicePrompt.system(isDrawing: true) + "\n\n" + HandsPrompt.instructions(asksBeforeRisky: true))
        XCTAssertFalse(app.system.contains("can't click"))
        let words = app.system.split(whereSeparator: \.isWhitespace).count
        XCTAssertLessThan(words, 2415, "Short, because every question brings it")
        let hands = HandsPrompt.instructions(asksBeforeRisky: true).split(whereSeparator: \.isWhitespace).count
        print("The instructions have \(words) words, \(hands) of them about acting")
        await app.shutdown()
    }

    func testAFlightIsOnlyWaitedForWhenThereIsOne() throws {
        let overlay = Overlay(state: try app(NotedHands()))
        XCTAssertEqual(overlay.fly(to: CGPoint(x: 50, y: 50), label: "", within: 0.16), 0, "it is hidden")
    }
}
