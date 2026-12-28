import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// How a task ends: what the person hears and sees, and what Claude is told with the next question.
@MainActor
final class TaskEndTests: HandsTestCase {
    private var step: String { StepMark.ofThisLaunch.text }

    private func isStopped(_ app: AppState, _ what: String = "it stopped") async throws {
        try await eventually(what) { app.phase == .idle && !app.isActing }
    }

    // MARK: - What Claude is told

    /// "Open Notes and write a list", and in the middle of it "also add bread". Claude remembers only that it said "sure".
    func testTheNextQuestionSaysWhereTheTaskWasStopped() async throws {
        answer("Sure, one shopping list.\n@do open \"Notes\"\n@do type \"Shopping list\\nMilk\"\n", "Which list?", "The blue one.")
        let hands = NotedHands()
        hands.slows = { if case .type = $0 { .seconds(30) } else { .zero } }
        let app = try app(hands)
        app.ask("Open Notes and write a list with milk and eggs")
        try await eventually("it types") { hands.performed.count == 2 }
        try await ask(app, "Also add bread")
        let prompt = try sent(1).prompt
        XCTAssertTrue(prompt.contains("It was not finished: they stopped it."), prompt)
        XCTAssertTrue(prompt.contains("1. open \"Notes\": done\n2. type 13 characters"), prompt)  // the first line of the text, up to its Return
        XCTAssertTrue(prompt.contains("cut off, part of it may be done"), prompt)
        XCTAssertFalse(prompt.contains("Milk"), prompt)
        XCTAssertTrue(prompt.hasSuffix("\n\nAlso add bread"), prompt)
        XCTAssertFalse(app.conversation.exchanges.contains { $0.user.contains("not finished") }, "the note is no part of the conversation")
        try await ask(app, "Which one is new?")
        XCTAssertFalse(try sent(2).prompt.contains("not finished"), "it was told once")
        await app.shutdown()
    }

    /// "Also add" and the keys are up too early, so it is said again at once. The first try never got an answer, and must not use up the note.
    func testTheNoteIsToldAgainIfNothingCameOfTheQuestion() async throws {
        answer("Sure.\n@do open \"Notes\"\n@do key a\n", "Which one?", "The blue one.")
        let hands = NotedHands()
        hands.slows = { if case .key = $0 { .seconds(30) } else { .zero } }
        let app = try app(hands)
        app.ask("Open Notes and write a list with milk and eggs")
        try await eventually("it types") { hands.performed.count == 2 }
        app.cancel()
        let note = try XCTUnwrap(app.hands.log.note)
        app.hands.log.begin()
        XCTAssertEqual(app.hands.log.note, note, "nobody has answered yet")
        try await ask(app, "Also add bread")
        XCTAssertTrue(try sent(1).prompt.contains("It was not finished: they stopped it."))
        XCTAssertNil(app.hands.log.note, "that was answered")
        try await ask(app, "Which one is new?")
        XCTAssertFalse(try sent(2).prompt.contains("not finished"))
        await app.shutdown()
    }

    func testANoIsTold() async throws {
        answer(Self.answerToSend, "No, it did not.")
        let app = try app(NotedHands())
        try await ask(app, "Send this to Anna")
        XCTAssertEqual(app.lastReply, "Okay, I left it and stopped there.")
        try await ask(app, "Did it go out?")
        let prompt = try sent(1).prompt
        XCTAssertTrue(prompt.contains("they said no to a step"), prompt)
        XCTAssertTrue(prompt.contains("1. \"Send\": not done, they said no"), prompt)
        await app.shutdown()
    }

    func testATaskThatWentWellNeedsNoNote() async throws {
        answer("@do key cmd+n\n@do done \"It is there.\"", "The blue one.")
        let app = try app(NotedHands())
        try await ask(app, "Make a new message")
        try await ask(app, "Which one is new?")
        XCTAssertFalse(try sent(1).prompt.contains("A note from Wisp"))
        await app.shutdown()
    }

    /// Whoever unlocks the Mac may be somebody else, and a forgotten conversation is forgotten.
    func testALockAndForgettingTakeTheNoteAway() async throws {
        for forget in [{ (app: AppState) in app.macWasLocked() }, { $0.clearHistory() }] {
            let hands = NotedHands(commandTime: .seconds(30))
            let app = try app(hands)
            answer("@do key a\n")
            app.ask("Type")
            try await eventually("it acts") { !hands.performed.isEmpty }
            app.cancel()
            XCTAssertNotNil(app.hands.log.note)
            forget(app)
            XCTAssertNil(app.hands.log.note)
            await app.shutdown()
            StubAPI.reset()
        }
    }

    func testWithoutThePermissionClaudeHearsThatNothingWasDone() async throws {
        answer("Sure.\n@do key cmd+n\n", "Nothing yet.")
        let app = try app(NotedHands(), tools: { throw AccessError.notAllowed })
        app.ask("Make a new message")
        try await eventually("it failed") { if case .failed = app.phase { true } else { false } }
        try await ask(app, "Is it there?")
        let prompt = try sent(1).prompt
        XCTAssertTrue(prompt.contains("None of its steps was carried out."), prompt)
        await app.shutdown()
    }

    // MARK: - What the person is told

    /// The mail is gone. "Stopped" alone would make them send it twice.
    func testAStopAfterSomethingWasSentSaysSo() async throws {
        answer("@do click e1\n@do key a\n")
        saysYes = true
        let hands = NotedHands()
        hands.slows = { if case .key = $0 { .seconds(30) } else { .zero } }
        let app = try app(hands)
        app.ask("Send it, and then type")
        try await eventually("it types") { hands.performed.count == 2 }
        hands.watcher.onStop?(.escape)
        try await isStopped(app)
        XCTAssertEqual(app.notice, "Stopped. It was already sent.")
        await app.shutdown()
    }

    func testAStopInTheMiddleSaysThatPartOfItIsDone() async throws {
        answer("@do key cmd+n\n@do key a\n")
        let hands = NotedHands()
        hands.slows = { $0 == .key(KeyChord(.character("a"))) ? .seconds(30) : .zero }
        let app = try app(hands)
        app.ask("Make a new message and type")
        try await eventually("it types") { hands.performed.count == 2 }
        hands.watcher.onStop?(.escape)
        try await isStopped(app)
        XCTAssertEqual(app.notice, "Stopped. Part of it is done.")
        await app.shutdown()
    }

    /// Control+Option+Left for a window manager.
    func testAnotherAppsShortcutSaysNothing() async throws {
        let hands = NotedHands(commandTime: .seconds(30))
        let app = try app(hands)
        answer("@do key a\n", "Yes.")
        app.ask("Type")
        try await eventually("it acts") { !hands.performed.isEmpty }
        app.notice = nil
        app.beginListening()
        app.abandonListening()
        XCTAssertTrue(app.isActing)
        XCTAssertNil(app.notice, "the task goes on")
        try await ask(app, "Is it there?")
        XCTAssertEqual(app.notice, "I stopped what I was doing.", "The question has ended it")
        app.notice = nil
        app.beginListening()
        app.abandonListening()
        XCTAssertNil(app.notice, "nothing was going on")
        await app.shutdown()
    }

    /// The panel has to go at the first step, and the sound may be off.
    func testHowATaskWentIsShownAsWell() async throws {
        let app = try app(NotedHands())
        answer("Sure.\n@do key cmd+n\n@do done \"It is in your calendar.\"", "Which one is new?", "@do key a\n", "Which calendar? The red one?", "The blue one.")
        try await ask(app, "Put this into my calendar")
        XCTAssertEqual(app.notice, "It is in your calendar.")
        try await ask(app, "What is that?")
        XCTAssertNil(app.notice, "an answer that only talks is in the panel")
        try await ask(app, "Put that into my calendar")
        XCTAssertEqual(app.notice, "The red one?", "Claude waits for an answer")
        await app.shutdown()
    }

    func testGivingUpSaysWhyAndHowFarItGot() {
        let log = TaskLog()
        func gaveUp(_ failure: HandsFailure, afterDoing isDone: Bool, _ limit: HandsLimit = .failures) -> String {
            log.begin()
            if isDone {
                log.note(.began(.open("Notes"), Aim()))
                log.note(.ended(hasWorked: true))
            }
            log.failed(failure)
            return log.words(forGivingUp: limit)
        }
        XCTAssertEqual(gaveUp(.unreadable, afterDoing: false), "That did not work, so I stopped here.")
        XCTAssertEqual(gaveUp(.noSuchApp, afterDoing: false), "That did not work: I could not find the app, so I stopped here.")
        XCTAssertEqual(gaveUp(.dimmed, afterDoing: true), "I did part of it, but then a button I needed was dimmed, so I stopped here.")
        XCTAssertEqual(gaveUp(.unreadable, afterDoing: true), "I did part of it, but then it did not work, so I stopped here.")
        XCTAssertEqual(gaveUp(.gone, afterDoing: false, .time), "This is taking too long, so I stopped here.")
        XCTAssertEqual(gaveUp(.gone, afterDoing: true, .turns), "This is taking too long, so I stopped here. Part of it is done.")
    }

    func testAFailedStepReachesTheWordsAtTheEnd() async throws {
        let hands = NotedHands()
        hands.fails = { _ in .dimmed }
        let app = try app(hands)
        answer("@do key a\n", "@do key b\n", "@do key c\n")
        try await ask(app, "Type")
        XCTAssertEqual(app.lastReply, "That did not work: a button I needed was dimmed, so I stopped here.")
        XCTAssertEqual(app.notice, app.lastReply)
        await app.shutdown()
    }

    // MARK: - The question before a risky step

    func testNobodyThereIsNotANo() throws {
        let app = try app(NotedHands())
        for (risk, words) in [
            (Risk.send, "I didn't send it, because you didn't answer."), (.delete, "I didn't delete it, because you didn't answer."),
            (.pay, "I didn't pay, because you didn't answer."), (.submit, "I didn't hand it in, because you didn't answer."),
        ] {
            app.hands.log.asked(RiskQuestion(risk: risk, app: "Mail", name: "Send"))
            XCTAssertEqual(app.lastWords(for: .stopped(.unanswered)), words)
        }
        XCTAssertNil(app.lastWords(for: .stopped(.escape)))
    }

    /// The sentence before it is heard to its end, and a sound says that Wisp waits.
    func testTheVoiceGoesOnWhileWispAsks() async throws {
        answer("Sure, I'll tell her you're coming.\n@do click e1\n@do done \"Sent.\"")
        let cues = NotedCues()
        let app = try app(NotedHands(), cues: cues)
        saysYes = true
        var heardMeanwhile: [String] = []
        let heard = heard
        onAsked = {
            app.speaker.enqueue("And still talking.")
            heardMeanwhile = heard.all
        }
        try await ask(app, "Reply that I'm coming")
        XCTAssertEqual(heardMeanwhile, ["Sure, I'll tell her you're coming.", "And still talking."], "a voice that is paused says nothing new")
        XCTAssertEqual(heard.all.last, "Sent.")
        XCTAssertEqual(cues.played, [.ask])
        await app.shutdown()
    }

    // MARK: - The connection

    /// The process of the plan has the pictures of the task. Between two steps it must not be replaced.
    func testNothingWarmsThePlanInTheMiddleOfATask() async throws {
        let app = try app(NotedHands())
        app.use(.plan)
        try setMode("say", to: "Yes.")
        try await eventually("the sign-in was checked") { try !launches().isEmpty && !app.connection.isCheckingPlan }
        let before = try launches().count
        app.openConnection()
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(try launches().count, before, "a process was started for nothing")
        await app.shutdown()
    }
}
