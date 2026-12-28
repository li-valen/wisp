import WispCore
import XCTest
@testable import Wisp

/// What ends the voice and the paper, and what stays on the screen then: Esc, and another voice while a sample is being said.
@MainActor
final class WrittenStopTests: WrittenTestCase {
    // MARK: Esc

    func testOneEscSilencesWispAndWipesTheMarksButNoBoard() async throws {
        let app = try app()
        StubAPI.answer = [
            "@board flow \"Login\"\n@node a \"Sign in\" start\n@circle 800 450 100 50 \"Here\"\n",
            "It is the round one in the middle of the window. Click it once, then wait until the page is there again.",
        ]
        var talking: [Bool] = []
        app.drawings.$isTalking.removeDuplicates().sink { talking += [$0] }.store(in: &watching)
        app.ask("How do I sign in?")
        try await eventually("it talks") { app.drawings.isTalking && !spoken.isEmpty && !app.drawings.boards.isEmpty }
        XCTAssertTrue(app.drawings.screens.hasMarks)
        XCTAssertTrue(app.drawings.onSilence())
        XCTAssertFalse(app.speaker.isSpeaking)
        XCTAssertFalse(app.drawings.screens.hasMarks)
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["Login"])
        XCTAssertEqual(app.phase, .idle)
        try await eventually("the key is given back") { !app.drawings.isTalking }
        XCTAssertFalse(app.lastReply.isEmpty, "What was said is still known")
        XCTAssertEqual(talking, [false, true, false], "The key is taken once and given back once")
        await app.shutdown()
    }

    /// The app in front needs its key: not for the 20 s of the marks, not while Wisp thinks or acts, and not while the panel is typed in.
    func testEscIsOnlyTakenWhileWispTalks() {
        func takes(_ isTalking: Bool, isPanelTyping: Bool = false, isActing: Bool = false) -> Bool {
            DrawingWindows.takesEscape(for: [], isPointerOnBoard: false, isPanelTyping: isPanelTyping, isActing: isActing, isTalking: isTalking)
        }
        XCTAssertTrue(takes(true))
        XCTAssertFalse(takes(false))
        XCTAssertFalse(takes(true, isPanelTyping: true))
        XCTAssertFalse(takes(true, isActing: true))
    }

    func testASecondEscRightAfterItClosesNoBoard() {
        let now = ContinuousClock.now
        let first = SilencingEsc().pressed(hasSilenced: true, at: now)
        XCTAssertFalse(first.closes)
        let second = first.next.pressed(hasSilenced: false, at: now + .milliseconds(200))
        XCTAssertFalse(second.closes, "A double press, as for stopping a task")
        XCTAssertTrue(second.next.pressed(hasSilenced: false, at: now + .milliseconds(300)).closes)
        XCTAssertTrue(first.next.pressed(hasSilenced: false, at: now + .milliseconds(400)).closes, "Two that are meant")
        XCTAssertTrue(SilencingEsc().pressed(hasSilenced: false, at: now).closes)
    }

    /// `phase` waits 0.6 s for a sentence that may still come. Once all of it was said, the first Esc closes the board.
    func testOnceTheVoiceHasEndedAnEscSilencesNothing() async throws {
        let app = try app(voice: patientVoice(0.3))
        StubAPI.answer = ["@board flow \"Login\"\n@node a \"Sign in\" start\nYou begin up here."]
        app.ask("How do I sign in?")
        try await eventually("it talks") { app.speaker.isSpeaking }
        try await eventually("it was said") { !app.speaker.isSpeaking }
        XCTAssertEqual(app.phase, .speaking)
        XCTAssertFalse(app.drawings.onSilence())
        XCTAssertEqual(app.phase, .speaking, "and nothing happened")
        try await finish(app)
        await app.shutdown()
    }

    /// Between two sentences nothing can be heard either, but more would come.
    func testWhileClaudeStillWritesAnEscSilencesBetweenTwoSentences() async throws {
        let app = try app(voice: patientVoice(0.1))
        (StubAPI.answer, StubAPI.pace) = (["The first one comes here. ", "The second one never does. ", "Nor does this."], 0.8)
        StubAPI.answer[0] = "@board flow \"Login\"\n" + (1 ... 12).map { "@node n\($0) \"A step with some words\"\n" }.joined() + StubAPI.answer[0]
        app.ask("How do I sign in?")
        try await eventually("the first one was said", within: 10) { !spoken.isEmpty && !app.speaker.isSpeaking }
        XCTAssertTrue(app.drawings.onSilence())
        XCTAssertEqual(app.phase, .idle)
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(spoken.count, 1)
        await app.shutdown()
    }

    // MARK: A sample of the voice

    func testANewVoiceSaysOneLineOnceTheSliderRests() async throws {
        let app = try app()
        for _ in 0 ..< 5 {
            app.playSample()
            try await Task.sleep(for: .milliseconds(40))
        }
        try await eventually("it was said") { !spoken.isEmpty }
        try await finish(app)
        XCTAssertEqual(spoken, [AppState.sampleLine])
        XCTAssertEqual(app.lastReply, "", "It is no answer")
        app.defaults.set(false, forKey: Switch.speakAnswers.rawValue)
        app.playSample()
        try await eventually("also while answers are written: who picks a voice wants to hear it") { spoken.count == 2 }
        XCTAssertEqual(written, [])
        await app.shutdown()
    }

    func testAQuestionIsNeverInterruptedByASample() async throws {
        let app = try app()
        app.playSample()
        app.ask("Where is Save?")
        app.playSample()
        try await finish(app)
        XCTAssertEqual(spoken, ["From the API."])
        await app.shutdown()
    }

    func testAMutedMacSaysWhyThereIsNoSample() async throws {
        let app = try app(isMuted: true)
        app.playSample()
        try await eventually("it says so") { app.notice != nil }
        XCTAssertEqual(spoken, [])
        XCTAssertEqual(app.phase, .idle)
        await app.shutdown()
    }

    /// Nothing was asked and nothing silenced, so the marked gap of a proof stays, and so does the slip that offers to do it.
    func testAnotherChoiceOnlyEndsTheSample() async throws {
        let app = try app(voice: patientVoice(1))
        app.drawings.clock = ManualClock()
        StubAPI.answer = ["@circle 800 450 100 50 \"Here\"\nIt is the round one."]
        app.ask("Where is Save?")
        try await finish(app)
        XCTAssertTrue(app.drawings.screens.hasMarks)
        let offer = app.drawings.handover.offer
        for count in 2 ... 3 {
            app.playSample()
            try await eventually("it is said") { spoken.count == count }
            XCTAssertTrue(app.drawings.screens.hasMarks)
        }
        app.playSample()
        XCTAssertFalse(app.speaker.isSpeaking, "The old one ends at once")
        XCTAssertEqual(app.phase, .idle)
        XCTAssertTrue(app.drawings.screens.hasMarks)
        XCTAssertEqual(app.drawings.handover.offer, offer)
        try await eventually("the last one is said") { spoken.count == 4 }
        try await finish(app)
        XCTAssertEqual(spoken.dropFirst(), [AppState.sampleLine, AppState.sampleLine, AppState.sampleLine])
        XCTAssertTrue(app.drawings.screens.hasMarks)
        await app.shutdown()
    }

    func testAQuestionEndsTheSampleAndIsAnswered() async throws {
        let app = try app(voice: patientVoice(0.6))
        app.playSample()
        try await eventually("it is said") { app.speaker.isSampling && app.speaker.isSpeaking }
        app.ask("Where is Save?")
        XCTAssertFalse(app.speaker.isSampling)
        try await finish(app)
        XCTAssertEqual(spoken, [AppState.sampleLine, "From the API."])
        await app.shutdown()
    }
}
