import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Talking without holding a key, from the first tap to the end.
@MainActor
final class HandsFreeTests: HandsFreeTestCase {
    // MARK: The taps

    func testThreeTapsBeginItAndThePanelStaysClosed() async throws {
        let app = try await ready()
        var opened = 0
        app.onDoublePress = { opened += 1 }
        try await taps(3, app)
        XCTAssertTrue(app.isHandsFree)
        XCTAssertTrue(app.handsFree.isEarOpen)
        XCTAssertEqual(app.phase, .idle, "Nothing is asked yet")
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(opened, 0)
        XCTAssertEqual(cues.played.last, .listen)
        XCTAssertEqual(app.notice, "I'm listening. Tap Control and Option to stop.")
        tap(app)
        isOver(app)
        XCTAssertEqual(cues.played.last, .heard)
        XCTAssertNil(app.notice)
        try await taps(2, app)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(opened, 0, "They belong to the one that has ended it")
        XCTAssertFalse(app.isHandsFree)
        await app.shutdown()
    }

    func testTwoTapsStillOpenThePanelAMomentLater() async throws {
        let app = try await ready()
        var opened = 0
        app.onDoublePress = { opened += 1 }
        try await taps(2, app)
        XCTAssertEqual(opened, 0, "A third one may come")
        try await eventually("it opens") { opened == 1 }
        XCTAssertFalse(app.isHandsFree)
        await app.shutdown()
    }

    func testItWorksWithAnotherShortcut() async throws {
        for (shortcut, down, up) in [(TalkShortcut.rightOption, [FakeKeyboard.Move.hold(.rightOption)], [FakeKeyboard.Move.hold([])]), (.f5, [.keyDown], [.keyUp])] {
            let app = try await ready()
            app.shortcuts.choose(shortcut)
            for _ in 0 ..< 3 {
                keyboard.play(down + [.wait(80)] + up + [.wait(100)], on: app.gate.hotkey)
                if !shortcut.isLone { try await Task.sleep(for: .milliseconds(90)) }
            }
            XCTAssertTrue(app.isHandsFree, shortcut.name)
            try await Task.sleep(for: .milliseconds(700))
            keyboard.play([.wait(900)] + down + [.wait(80)] + up, on: app.gate.hotkey)
            XCTAssertFalse(app.isHandsFree, shortcut.name)
            await app.shutdown()
        }
    }

    // MARK: Asking

    func testAQuestionGoesOutByItselfAndThenItListensAgain() async throws {
        answer("In the toolbar.", "Behind the chart.")
        let app = try await listening(to: "where is the chart button", "and where is the legend")
        try await eventually("it asks by itself", within: 6) { StubAPI.questions.count >= 1 }
        XCTAssertTrue(try sent(0).prompt.contains("where is the chart button"))
        try await eventually("it has asked the second one, too", within: 10) { StubAPI.questions.count >= 2 && self.heard.all.last == "Behind the chart." }
        XCTAssertTrue(try sent(StubAPI.questions.count - 1).prompt.contains("and where is the legend"))
        try await eventually("it listens again") { app.phase == .idle && app.handsFree.isEarOpen }
        XCTAssertEqual(app.conversation.exchanges.map(\.user), ["where is the chart button", "and where is the legend"])
        XCTAssertEqual(cues.played, [.listen], "One sound at the beginning, and none for each question")
        app.endHandsFree()
        isOver(app)
        await app.shutdown()
    }

    func testAPauseInTheMiddleOfASentenceCutsNothing() async throws {
        answer("Done thinking.")
        let app = try await listening([Self.says([("show me the", 300), ("chart button please", 2_700)])])
        try await eventually("it asks", within: 8) { StubAPI.questions.count >= 1 && app.phase == .idle }
        XCTAssertEqual(app.conversation.exchanges.map(\.user), ["show me the chart button please"])
        app.endHandsFree()
        await app.shutdown()
    }

    /// The sentence seemed to be over, and the question was on its way.
    func testWhoeverGoesOnRightAfterItAsksBothHalvesInOne() async throws {
        answer("One.", "Both.")
        StubAPI.pace = 1.5
        let app = try await ready(["where is the chart button", "in the second window here"].map(Self.says))
        app.handsFree.timing.secondThought = .seconds(2)
        app.startHandsFree()
        try await eventually("it asks again with all of it", within: 10) { app.lastQuestion == "where is the chart button in the second window here" }
        XCTAssertFalse(heard.all.contains("One."))
        app.endHandsFree()
        await app.shutdown()
    }

    /// Wisp would hear itself.
    func testTheMicrophoneIsShutWhileWispTalks() async throws {
        voice = patient(1.2)
        answer("It is up here in the corner.")
        let app = try await listening(to: "where is the chart button")
        try await eventually("it talks", within: 6) { app.speaker.isSpeaking && self.heard.all.count == 1 }
        for _ in 0 ..< 8 {
            try await Task.sleep(for: .milliseconds(100))
            if app.speaker.isSpeaking { XCTAssertFalse(app.dictation.isListening) }
        }
        try await eventually("it listens again") { app.handsFree.isEarOpen }
        XCTAssertFalse(app.speaker.isSpeaking)
        app.endHandsFree()
        await app.shutdown()
    }

    // MARK: Noise

    func testNoiseAndPassingWordsAskNothing() async throws {
        let app = try await listening(["No", "Yeah thank you", "Hmm"].map(Self.says), silence: .seconds(3))
        try await eventually("it has given up", within: 8) { !app.isHandsFree }
        isOver(app)
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(app.phase, .idle)
        XCTAssertNil(app.notice)
        await app.shutdown()
    }

    /// "Yeah", to somebody else, does not stand in front of the next question.
    func testWhatWasLeftAloneIsForgotten() async throws {
        answer("In the toolbar.")
        let app = try await listening(to: "yeah okay", "where is the chart button")
        try await eventually("it was answered", within: 8) { self.heard.all.last == "In the toolbar." && app.phase == .idle }
        XCTAssertEqual(app.conversation.exchanges.map(\.user), ["where is the chart button"])
        app.endHandsFree()
        await app.shutdown()
    }

    /// A film at the other end of the room, once it is known how loud the person is.
    func testSomebodyFarAwayIsNotAsked() async throws {
        answer("In the toolbar.")
        let app = try await listening([Self.says("where is the chart button"), Self.says([("he never came back to the house", 300)], voice: -44)], silence: .seconds(4))
        try await eventually("it was answered", within: 8) { self.heard.all.last == "In the toolbar." && app.phase == .idle }
        try await eventually("it has given up", within: 10) { !app.isHandsFree }
        XCTAssertEqual(app.conversation.exchanges.count, 1)
        await app.shutdown()
    }

    func testEndlessTalkIsNoQuestion() async throws {
        let film = Self.says([((1 ... 60).map { "word\($0)" }.joined(separator: " "), 200)])
        let app = try await ready([film, film, film])
        app.handsFree.timing.longest = .seconds(1.5)
        app.startHandsFree()
        try await eventually("it gives up", within: 10) { !app.isHandsFree }
        XCTAssertEqual(app.notice, AppState.wordsForEndlessTalk)
        isOver(app)
        XCTAssertEqual(app.conversation.exchanges.count, 0)
        await app.shutdown()
    }

    // MARK: The end

    func testWordsThatEndIt() async throws {
        for words in ["stop listening", "that's all", "never mind", "stop"] {
            let app = try await listening(to: words)
            try await eventually(words, within: 6) { !app.isHandsFree }
            isOver(app)
            XCTAssertEqual(app.phase, .idle)
            XCTAssertEqual(StubAPI.questions.count, 0, words)
            await app.shutdown()
        }
    }

    func testEscapeLockAndSleepEndIt() async throws {
        let ends: [(String, (AppState) -> Void)] = [
            ("Escape", { _ = $0.drawings.escape(over: nil, after: SilencingEsc()) }), ("lock", { $0.gate.onLock?() }), ("sleep", { $0.gate.onSleep?() }), ("panel", { $0.endHandsFree() }),
        ]
        for (name, end) in ends {
            let app = try await listening([])
            try await eventually("Escape comes here") { app.drawings.isTalking }
            end(app)
            isOver(app)
            XCTAssertEqual(app.phase, .idle, name)
            try await eventually("Escape is for the others again") { !app.drawings.isTalking }
            await app.shutdown()
        }
    }

    func testEscapeWhileItTalksSilencesItAndEndsIt() async throws {
        voice = patient(4)
        answer("It is up here.")
        let app = try await listening(to: "where is the chart button")
        try await eventually("it talks", within: 6) { app.speaker.isSpeaking }
        _ = app.drawings.escape(over: nil, after: SilencingEsc())
        XCTAssertFalse(app.speaker.isSpeaking)
        isOver(app)
        await app.shutdown()
    }

    func testOneTapWhileItTalksSilencesItAndItListensAtOnce() async throws {
        voice = patient(4)
        answer("It is up here.")
        let app = try await listening(to: "where is the chart button")
        try await eventually("it talks", within: 6) { app.speaker.isSpeaking }
        tap(app)
        XCTAssertFalse(app.speaker.isSpeaking)
        XCTAssertTrue(app.isHandsFree)
        try await eventually("it listens", within: 0.5) { app.handsFree.isEarOpen }
        app.endHandsFree()
        await app.shutdown()
    }

    func testAMicrophoneThatGivesNothingEndsIt() async throws {
        var deaf = SpokenScript.silence
        deaf.microphoneDelay = .seconds(60)
        let app = try await ready([deaf])
        app.handsFree.timing.gone = .milliseconds(600)
        app.startHandsFree()
        try await eventually("it gives up", within: 4) { !app.isHandsFree }
        XCTAssertEqual(app.notice, AppState.wordsForNoSound)
        isOver(app)
        await app.shutdown()
    }

    // MARK: Beside a hold

    func testAnOrdinaryHoldInBetweenAsksAndItGoesOnAfterwards() async throws {
        answer("In the toolbar.")
        let app = try await listening([.silence, Self.says([("where is it", 50)])])
        keyboard.play([.hold([.control, .option])], on: app.gate.hotkey)
        XCTAssertFalse(app.handsFree.isEarOpen)
        try await Task.sleep(for: .milliseconds(1_000))
        keyboard.play([.hold([])], on: app.gate.hotkey)
        try await eventually("it was answered", within: 6) { app.conversation.exchanges.count == 1 && app.phase == .idle }
        XCTAssertTrue(app.isHandsFree)
        try await eventually("it listens again") { app.handsFree.isEarOpen }
        app.endHandsFree()
        await app.shutdown()
    }

    func testATypedQuestionInBetween() async throws {
        answer("It is.")
        let app = try await listening([])
        app.ask("Is it open?")
        try await eventually("it was answered") { self.heard.all.last == "It is." && app.phase == .idle }
        try await eventually("it listens again") { app.handsFree.isEarOpen }
        app.endHandsFree()
        await app.shutdown()
    }

    // MARK: In a task

    private func working(_ sentences: String..., then more: String...) async throws -> AppState {
        hands.slows = { if case .type = $0 { .milliseconds(400) } else { .zero } }
        answer("Sure.\n" + (1 ... 24).map { "@do type \"\($0)\"\n" }.joined() + "@do done \"There.\"")
        for text in more { answer(text) }
        let app = try await ready(sentences.map { Self.says([($0, 1_200)]) })
        app.ask("Write it down")
        try await eventually("it writes") { app.isActing && self.hands.performed.count >= 2 }
        app.startHandsFree()
        return app
    }

    func testWhatIsSaidDuringATaskGoesIntoIt() async throws {
        let app = try await working("use tuesday instead please", then: "@do key return\n@do done \"It is on Tuesday.\"")
        let before = hands.performed.count
        try await eventually("it goes on while it listens") { app.handsFree.isEarOpen && app.isActing && self.hands.performed.count > before }
        try await eventually("Claude has it", within: 8) { StubAPI.questions.count == 2 }
        XCTAssertTrue(try sent(1).prompt.contains("They have just said: \"use tuesday instead please\""))
        XCTAssertNil(app.stoppedLog)
        try await eventually("it is done", within: 8) { !app.isActing && app.phase == .idle }
        XCTAssertTrue(app.isHandsFree)
        app.endHandsFree()
        await app.shutdown()
    }

    func testStopEndsTheTaskAndNotTheListening() async throws {
        let app = try await working("stop")
        try await eventually("it has stopped", within: 6) { !app.isActing }
        try await eventually("it listens again") { app.phase == .idle && app.handsFree.isEarOpen }
        XCTAssertTrue(app.isHandsFree)
        XCTAssertEqual(StubAPI.questions.count, 1)
        app.endHandsFree()
        await app.shutdown()
    }

    func testATapOrThatsAllDuringATaskOnlyEndsTheListening() async throws {
        let app = try await working("that's all")
        try await eventually("it no longer listens", within: 6) { !app.isHandsFree }
        XCTAssertTrue(app.isActing)
        app.startHandsFree()
        tap(app)
        XCTAssertFalse(app.isHandsFree)
        XCTAssertTrue(app.isActing)
        app.cancel()
        await app.shutdown()
    }
}
