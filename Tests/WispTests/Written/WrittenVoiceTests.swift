import XCTest
@testable import Wisp

/// What stands on paper, in which order and for how long, on a clock that only the test moves.
@MainActor
final class WrittenVoiceTests: XCTestCase {
    private var clock = ManualClock()
    private var paper = WrittenVoice()
    private var ends = 0
    private var shown: String? { paper.slip?.text.lines.joined(separator: " ") }

    override func setUp() async throws {
        (clock, paper, ends) = (ManualClock(), WrittenVoice(), 0)
        paper.clock = clock
        paper.onRead = { [unowned self] in ends += 1 }
    }

    /// Lets everything run that this wakes.
    private func pass(_ milliseconds: Int) async throws {
        try await until("somebody waits") { clock.sleeping > 0 }
        clock.advance(by: .milliseconds(milliseconds))
        for _ in 0 ..< 20 { await Task.yield() }
        try await Task.sleep(for: .milliseconds(5))
    }

    func testEachSentenceIsASlipOfItsOwnAndStandsLongEnough() async throws {
        paper.add("Open the File menu.")
        paper.add("Then choose Export.")
        XCTAssertEqual(shown, "Open the File menu.", "at once")
        let first = try XCTUnwrap(paper.slip)
        try await pass(1100)
        XCTAssertEqual(paper.slip, first)
        try await pass(100)
        XCTAssertEqual(shown, "Then choose Export.")
        XCTAssertNotEqual(paper.slip?.id, first.id, "It is another slip and not a longer one")
        XCTAssertEqual(ends, 0)
        try await pass(1200)
        XCTAssertEqual(ends, 1, "Everything was read")
        XCTAssertFalse(paper.isReading)
        XCTAssertEqual(shown, "Then choose Export.", "Whoever looked away finds the last one still there")
        try await pass(3000)
        XCTAssertNil(paper.slip)
    }

    func testASentenceThatComesLaterStandsThereAtOnce() async throws {
        paper.add("First this.")
        try await pass(1200)
        XCTAssertEqual(ends, 1)
        paper.add("Then that.")
        XCTAssertEqual(shown, "Then that.")
        XCTAssertTrue(paper.isReading)
    }

    func testALongSentenceIsReadInParts() async throws {
        paper.add(SlipTextTests.long + ".")
        let first = try XCTUnwrap(paper.slip)
        XCTAssertTrue(paper.isReading)
        try await pass(7000)
        XCTAssertNotEqual(paper.slip?.id, first.id)
        XCTAssertEqual(ends, 0)
    }

    /// The slip flies along with the ember, and nobody reads well then.
    func testAFlightComesOnTopOfTheTimeToRead() async throws {
        paper.flies(for: 1)
        paper.add("Up here.")
        paper.add("Then that.")
        try await pass(2100)
        XCTAssertEqual(shown, "Up here.")
        try await pass(100)
        XCTAssertEqual(shown, "Then that.")
        paper.flies(for: 0.5)
        try await pass(1200)
        XCTAssertEqual(ends, 0)
        try await pass(500)
        XCTAssertEqual(ends, 1)
    }

    /// Draw lines run the moment they arrive, so with several `@point` lines all flights are over while the first sentence still stands.
    func testAFlightInTheMiddleOnlyAddsItsOwnTime() async throws {
        paper.add("It is up here, in the second group from the left, right beside the button for printing.")
        let first = try XCTUnwrap(paper.slip)
        XCTAssertEqual(first.text.readingTime, .milliseconds(4350))
        for _ in 0 ..< 3 {
            try await pass(1000)
            paper.flies(for: 0.5)
        }
        try await pass(2800)  // 5.8 s so far
        XCTAssertEqual(ends, 0)
        try await pass(100)
        XCTAssertEqual(ends, 1, "4.35 s to read and 1.5 s of flying")
    }

    /// Three at once are one flight, to the last of them.
    func testANewFlightTakesThePlaceOfTheOneBefore() async throws {
        paper.add("Up here.")
        for seconds in [0.9, 0.7, 0.5] { paper.flies(for: seconds) }
        try await pass(1650)
        XCTAssertEqual(ends, 0)
        try await pass(100)
        XCTAssertEqual(ends, 1)
    }

    func testAFlightDuringAPauseTakesNothingAway() async throws {
        paper.add("Up here.")
        paper.pause()
        paper.flies(for: 0.5)
        XCTAssertEqual(clock.sleeping, 0)
        paper.resume()
        try await pass(1650)
        XCTAssertEqual(ends, 0)
        try await pass(100)
        XCTAssertEqual(ends, 1)
    }

    // MARK: Holding the keys

    /// Until the hold is a question, what Wisp says only waits.
    func testAPauseHoldsTheSlipAndGivesItItsTimeBack() async throws {
        paper.add("First this.")
        paper.add("Then that.")
        try await pass(1000)
        paper.pause()
        XCTAssertEqual(clock.sleeping, 0)
        clock.advance(by: .seconds(60))
        XCTAssertEqual(shown, "First this.")
        paper.add("And this.")
        XCTAssertEqual(shown, "First this.")
        paper.resume()
        try await pass(1200)
        XCTAssertEqual(shown, "Then that.")
        try await pass(1200)
        XCTAssertEqual(shown, "And this.")
    }

    func testWhatComesDuringAPauseWaitsForItsEnd() async throws {
        paper.pause()
        paper.add("First this.")
        XCTAssertNil(paper.slip)
        paper.resume()
        XCTAssertEqual(shown, "First this.")
    }

    func testStoppingTakesEverythingAwayAtOnce() async throws {
        paper.add("First this.")
        paper.add("Then that.")
        paper.stop()
        XCTAssertNil(paper.slip)
        XCTAssertFalse(paper.isReading)
        XCTAssertFalse(paper.hasSaid("First this."))
        XCTAssertEqual(clock.sleeping, 0)
        paper.add("Another answer.")
        XCTAssertEqual(shown, "Another answer.")
        XCTAssertEqual(ends, 0)
    }

    // MARK: The person's own words

    func testAQuestionStandsThereUntilTheAnswerBegins() async throws {
        paper.show(heard: "Where is Save?")
        XCTAssertNil(paper.slip, "An answer that is there already is not covered for a moment by the question")
        try await pass(250)
        XCTAssertEqual(shown, "“Where is Save?”")
        XCTAssertEqual(paper.slip?.isQuestion, true)
        clock.advance(by: .seconds(60))
        XCTAssertEqual(shown, "“Where is Save?”")
        XCTAssertFalse(paper.isReading, "Nobody waits for it")
        paper.answerBegins()
        XCTAssertNil(paper.slip)
    }

    func testAnAnswerThatIsThereAtOnceShowsNoQuestion() async throws {
        paper.show(heard: "Where is Save?")
        paper.answerBegins()
        XCTAssertEqual(clock.sleeping, 0)
        XCTAssertNil(paper.slip)
    }

    func testTheFirstSentenceTakesThePlaceOfTheQuestion() async throws {
        paper.show(heard: "Where is Save?")
        try await pass(250)
        paper.add("Up here.")
        XCTAssertEqual(shown, "Up here.")
        XCTAssertEqual(paper.slip?.isQuestion, false)
    }

    func testAnswerBeginningTakesNoSentenceAway() {
        paper.add("Up here.")
        paper.answerBegins()
        XCTAssertEqual(shown, "Up here.")
        paper.show(heard: "Where is Save?")
        XCTAssertEqual(shown, "Up here.")
    }

    // MARK: Others beside the ember

    func testItKnowsWhatItHasSaid() {
        paper.add("I saved it.")
        paper.add("Shall I send it, too?")
        for words in ["I saved it.", "Shall I send it, too?", "I saved it. Shall I send it, too?", "I saved it.\nShall I send it, too?"] {
            XCTAssertTrue(paper.hasSaid(words), words)
        }
        for words in ["", "Press Esc twice to stop me."] { XCTAssertFalse(paper.hasSaid(words), words) }
    }

    /// The slip "Do it for me" may hang right there.
    func testTheLastSentenceMakesWayButOneThatIsBeingReadDoesNot() async throws {
        paper.add("Up here.")
        paper.makeWay()
        XCTAssertEqual(shown, "Up here.")
        try await pass(1200)
        paper.makeWay()
        XCTAssertNil(paper.slip)
        XCTAssertEqual(clock.sleeping, 0)
    }
}
