import HeadStartFakes
import XCTest
@testable import HeadStartCore

/// A transcript also rests between two words of somebody who speaks slowly. The sound tells the difference.
@MainActor
final class VoiceTests: HeadStartTestCase {
    private let question = "what is the capital of France"

    /// A word every 400 ms, which is longer than the transcript has to rest.
    private func saySlowly(_ text: String, from start: Int) async -> Int {
        var (time, said) = (start, "")
        for word in text.split(separator: " ") {
            await run(time)
            said += (said.isEmpty ? "" : " ") + word
            headStart.heard(said)
            time += 400
        }
        return time - 400
    }

    func testNothingIsGuessedBetweenTwoWords() async throws {
        start()
        headStart.pressed()
        await run(100)
        headStart.voice(quietFor: nil)
        let last = await saySlowly(question, from: 300)
        XCTAssertTrue(work.asked.isEmpty)
        // The last word was recognized 100 ms after it was said.
        headStart.voice(quietFor: .zero)
        headStart.heard(question + "?")
        await run(last + 1000)
        XCTAssertEqual(work.asked, [question + "?"])
        assertEarly(try await finish(at: last + 1500, with: question), words: question + "?")
    }

    func testWithoutTheSoundOnlyTheTranscriptCounts() async {
        start()
        headStart.pressed()
        _ = await saySlowly(question, from: 300)
        XCTAssertEqual(work.asked.first, "what is the capital")
    }

    func testTheLastWordMayStillBeOnItsWay() async {
        start()
        headStart.pressed()
        headStart.voice(quietFor: nil)
        let last = await say("what is the capital of", from: 300)
        await run(last + 50)
        headStart.voice(quietFor: .zero)
        await run(last + 500)
        XCTAssertTrue(work.asked.isEmpty, "the sound has only just ended, and no text came after it")
        headStart.heard(question)
        await run(last + 760)
        XCTAssertEqual(work.asked, [question])
    }

    /// What the room sounds like is only known after a while of it.
    func testAPauseCountsFromItsBeginningAlsoWhenItIsNoticedLate() async {
        start()
        headStart.pressed()
        headStart.voice(quietFor: nil)
        let last = await say(question, from: 300)
        await run(last + 240)
        headStart.voice(quietFor: .milliseconds(300))
        await run(last + 1000)
        XCTAssertEqual(asked(question), .milliseconds(last + 250 + 150), "at once, but for the picture")
    }

    func testAWordThatNeverComesDoesNotHoldItUpForLong() async {
        start()
        headStart.pressed()
        headStart.voice(quietFor: nil)
        let last = await say(question, from: 300)
        await run(last + 50)
        headStart.voice(quietFor: .zero)
        await run(last + 700)
        XCTAssertEqual(work.moment { $0 == .asked(question, look: 3) || $0 == .asked(question, look: 2) }, .milliseconds(last + 650))
    }

    func testTheUserMayGoOnTalkingBeforeTheTimeIsUp() async {
        start()
        headStart.pressed()
        headStart.voice(quietFor: nil)
        let last = await say(question, from: 300)
        headStart.voice(quietFor: .zero)
        headStart.heard(question + ".")
        await run(last + 200)
        headStart.voice(quietFor: nil)
        await run(last + 800)
        XCTAssertTrue(work.asked.isEmpty)
        headStart.heard(question + " and of Spain")
        await run(last + 1600)
        XCTAssertTrue(work.asked.isEmpty)
    }

    /// Next to a soft voice, or in a noisy room, the meter calls everything a voice. The words are complete all the same.
    func testASoundThatNeverEndsOnlyDelaysTheGuess() async throws {
        start()
        headStart.pressed()
        headStart.voice(quietFor: nil)
        let last = await say(question, from: 300)
        assertEarly(try await finish(at: last + 2500, with: question), words: question)
        XCTAssertEqual(asked(question), .milliseconds(last + 900))
    }

    /// Noise around the threshold sounds like a voice that has only just ended, again and again.
    func testNoiseThatComesAndGoesDoesNotPutTheGuessOffForever() async {
        start()
        headStart.pressed()
        headStart.voice(quietFor: nil)
        let last = await say(question, from: 300)
        for step in 1...10 {
            await run(last + step * 300)
            headStart.voice(quietFor: nil)
            headStart.voice(quietFor: .zero)
        }
        XCTAssertGreaterThanOrEqual(asked(question) ?? .zero, .milliseconds(last + 900))
        XCTAssertLessThanOrEqual(asked(question) ?? .seconds(99), .milliseconds(last + 1100))
    }

    /// "Open mail from Anna": the first two words are recognized, and a consonant sounds like the end.
    func testAnAppIsNotOpenedInTheMiddleOfASentence() async {
        start()
        work.apps = [AppName(name: "Mail", isRunning: true)]
        headStart.pressed()
        headStart.voice(quietFor: nil)
        await say("open mail", from: 300)
        await run(800)
        headStart.voice(quietFor: .zero)
        await run(843)
        headStart.voice(quietFor: nil)
        await run(900)
        headStart.heard("open mail from Anna")
        headStart.voice(quietFor: .zero)
        await run(4000)
        XCTAssertNil(work.moment(of: .opened("Mail")))
    }

    func testAnAppAtTheEndWaitsForThePauseAndOneBeforeAnAndDoesNot() async {
        for (words, opens) in [("open notes", false), ("open notes and", true)] {
            start()
            work.apps = [AppName(name: "Notes", isRunning: true)]
            let begin = Int(clock.now / .milliseconds(1))
            headStart.pressed()
            headStart.voice(quietFor: nil)
            let last = await say(words, from: begin + 300)
            await run(last + 1000)
            // "Notes" comes 200 ms after "open", and the app takes 200 ms to come.
            let expected: Moment? = opens ? .milliseconds(begin + 500 + 250 + 200) : nil
            XCTAssertEqual(work.moment(of: .opened("Notes")), expected, words)
            headStart.voice(quietFor: .zero)
            await run(last + 1500)
            XCTAssertNotNil(work.moment(of: .opened("Notes")), words)
        }
    }
}
