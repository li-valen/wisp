import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Whole questions with the sound off, with the switch off and with the voice on.
@MainActor
final class WrittenQuestionTests: WrittenTestCase {
    // MARK: Nobody can hear it

    func testMutedNothingReachesTheVoiceAndEverythingThePaper() async throws {
        let app = try app(isMuted: true)
        StubAPI.answer = ["Open the File menu. ", "Then choose Export."]
        app.ask("How do I export this?")
        try await finish(app)
        XCTAssertEqual(written, ["Open the File menu.", "Then choose Export."])
        XCTAssertEqual(spoken, [])
        XCTAssertEqual(app.lastReply, "Open the File menu. Then choose Export.")
        XCTAssertEqual(app.conversation.exchanges.map(\.assistant), [app.lastReply], "Claude hears nothing of it")
        await app.shutdown()
    }

    func testTheMarksCountFromTheLastSentenceThatWasRead() async throws {
        let app = try app(isMuted: true)
        let clock = ManualClock()
        app.drawings.clock = clock
        StubAPI.answer = ["@circle 800 450 100 50 \"Here\"\nIt is the round one. Click it once."]
        app.ask("Where is Save?")
        try await eventually("the first one is being read") { written.count == 1 }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(clock.sleeping, 0, "Nothing counts while there is something to read")
        XCTAssertEqual(app.phase, .speaking)
        try await finish(app)
        XCTAssertEqual(written.count, 2)
        try await eventually("they count now") { clock.sleeping == 1 }
        XCTAssertTrue(app.drawings.screens.hasMarks)
        clock.advance(by: .seconds(20))
        try await eventually("they are gone") { !app.drawings.screens.hasMarks }
        await app.shutdown()
    }

    func testTheSwitchWritesWithTheSoundOn() async throws {
        let app = try app()
        app.defaults.set(false, forKey: Switch.speakAnswers.rawValue)
        app.ask("Where is Save?")
        try await finish(app)
        XCTAssertEqual(written, ["From the API."])
        XCTAssertEqual(spoken, [])
        await app.shutdown()
    }

    func testMutingInTheMiddleGoesOnInWriting() async throws {
        let app = try app()
        StubAPI.answer = ["Open the File menu, which is at the very top. Then choose Export and pick a folder for it. Then you are done with all of it."]
        app.ask("How do I export this?")
        try await eventually("it talks") { !spoken.isEmpty }
        isMuted.withLock { $0 = true }
        try await eventually("it writes") { !written.isEmpty }
        try await finish(app)
        XCTAssertTrue(app.lastReply.hasSuffix("Then you are done with all of it."))
        XCTAssertEqual(written.last, "Then you are done with all of it.")
        await app.shutdown()
    }

    /// An answer with a board or a proof streams for many seconds, and that is what is asked in a lecture. Nothing may be lost until Claude is done.
    func testNothingIsLostWhenItIsMutedWhileClaudeStillWrites() async throws {
        let app = try app(voice: patientVoice(0.5))
        (StubAPI.answer, StubAPI.pace) = (Self.longAnswer, 0.7)
        app.ask("Explain this")
        try await eventually("it talks", within: 10) { !spoken.isEmpty }
        isMuted.withLock { $0 = true }
        try await eventually("it writes") { !written.isEmpty }
        XCTAssertNotNil(app.draft, "long before all of the answer is here")
        try await finish(app)
        XCTAssertEqual(written, Self.longSentences, "The one that was being said comes once more, whole")
        XCTAssertEqual(spoken, [Self.longSentences[0]])
        await app.shutdown()
    }

    /// Between two sentences nobody talks and nobody looks. The next one was given to a voice that nobody heard.
    func testNothingIsLostWhenItIsMutedBetweenTwoSentences() async throws {
        let app = try app(voice: patientVoice(0.2))
        (StubAPI.answer, StubAPI.pace) = (Self.longAnswer, 0.7)
        app.ask("Explain this")
        try await eventually("the first one was said", within: 10) { !spoken.isEmpty && !app.speaker.isSpeaking }
        isMuted.withLock { $0 = true }
        try await finish(app)
        XCTAssertEqual(written, Array(Self.longSentences.dropFirst()))
        await app.shutdown()
    }

    private static let longSentences = ["First", "Second", "Third", "Fourth"].map { "\($0) you put the two of them side by side." }
    /// The board makes the first piece long. The URL loading system holds back a short one.
    private static let longAnswer = [
        "@board flow \"Login\"\n" + (1 ... 12).map { "@node n\($0) \"A step with some words\"\n" }.joined() + longSentences[0] + " ",
    ] + longSentences.dropFirst().map { $0 + " " }

    /// The first step comes while the first sentence is still being read, and how the task ended stands there once.
    func testATaskWaitsForNoReader() async throws {
        let hands = NotedHands()
        let app = try app(isMuted: true, hands: hands)
        let mark = StepMark.ofThisLaunch.text
        StubAPI.answer = ["Sure, I am making a new message for you now.\n", "\(mark) key cmd+n\n", "\(mark) done \"It is there.\"\n"]
        app.ask("Make a new message")
        try await eventually("the step is done") { !hands.performed.isEmpty }
        XCTAssertEqual(written, ["Sure, I am making a new message for you now."])
        XCTAssertTrue(app.speaker.paper.isReading)
        try await finish(app)
        XCTAssertEqual(written, ["Sure, I am making a new message for you now.", "It is there."])
        XCTAssertEqual(spoken, [])
        XCTAssertTrue(app.speaker.paper.hasSaid(try XCTUnwrap(app.notice)), "or it would hang there twice")
        await app.shutdown()
    }

    // MARK: What it understood

    func testTheQuestionStandsThereUntilTheFirstWordAndTheVoiceIsNotWritten() async throws {
        let app = try app()
        (StubAPI.answer, StubAPI.pace) = (["", "", "From", " the API."], 0.35)
        try await talk(app)
        try await eventually("it shows what it understood") { app.speaker.paper.slip?.isQuestion == true }
        XCTAssertEqual(app.phase, .thinking)
        try await eventually("the answer begins") { app.speaker.paper.slip == nil }
        try await finish(app)
        XCTAssertEqual(asked.count, 1)
        XCTAssertEqual(written, [], "With the voice on there is no second text on the screen")
        XCTAssertEqual(app.lastQuestion, app.conversation.exchanges.last?.user)
        XCTAssertFalse(app.lastQuestion.isEmpty)
        app.clearHistory()
        XCTAssertEqual(app.lastQuestion, "")
        await app.shutdown()
    }

    func testATypedQuestionIsOnlyInThePanel() async throws {
        let app = try app()
        (StubAPI.answer, StubAPI.pace) = (["", "From the API."], 0.35)
        app.ask("Where is Save?")
        try await finish(app)
        XCTAssertEqual(slips, [])
        XCTAssertEqual(app.lastQuestion, "Where is Save?")
        await app.shutdown()
    }

    func testAFailureTakesTheQuestionAway() async throws {
        let app = try app()
        (StubAPI.answer, StubAPI.stop, StubAPI.pace) = ([""], nil, 0.6)
        try await talk(app)
        try await eventually("it stands there") { app.speaker.paper.slip != nil }
        try await eventually("it failed", within: 15) { if case .failed = app.phase { true } else { false } }
        XCTAssertNil(app.speaker.paper.slip)
        await app.shutdown()
    }

    // MARK: What Wisp says by itself

    /// `notice` goes to the panel and beside the ember, where the same words stand already.
    func testWhatWispSaysByItselfStandsThereOnce() async throws {
        let app = try app(isMuted: true)
        app.ask("Hints first.")
        try await eventually("it stands there") { app.notice != nil }
        XCTAssertEqual(written.count, 1)
        XCTAssertTrue(app.speaker.paper.hasSaid(try XCTUnwrap(app.notice)))
        try await finish(app)
        await app.shutdown()
    }
}
