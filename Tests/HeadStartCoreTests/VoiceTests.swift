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
        headStart.voice(isTalking: true)
        let last = await saySlowly(question, from: 300)
        XCTAssertTrue(work.asked.isEmpty)
        // The last word was recognized 100 ms after it was said.
        headStart.voice(isTalking: false)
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
        headStart.voice(isTalking: true)
        let last = await say("what is the capital of", from: 300)
        await run(last + 50)
        headStart.voice(isTalking: false)
        await run(last + 500)
        XCTAssertTrue(work.asked.isEmpty, "the sound has only just ended, and no text came after it")
        headStart.heard(question)
        await run(last + 760)
        XCTAssertEqual(work.asked, [question])
    }

    func testAWordThatNeverComesDoesNotHoldItUpForLong() async {
        start()
        headStart.pressed()
        headStart.voice(isTalking: true)
        let last = await say(question, from: 300)
        await run(last + 50)
        headStart.voice(isTalking: false)
        await run(last + 700)
        XCTAssertEqual(work.moment { $0 == .asked(question, look: 3) || $0 == .asked(question, look: 2) }, .milliseconds(last + 650))
    }

    func testTheUserMayGoOnTalkingBeforeTheTimeIsUp() async {
        start()
        headStart.pressed()
        headStart.voice(isTalking: true)
        let last = await say(question, from: 300)
        headStart.voice(isTalking: false)
        headStart.heard(question + ".")
        await run(last + 200)
        headStart.voice(isTalking: true)
        await run(last + 3000)
        XCTAssertTrue(work.asked.isEmpty)
    }

    func testAnAppAtTheEndWaitsForThePauseAndOneBeforeAnAndDoesNot() async {
        for (words, opens) in [("open notes", false), ("open notes and", true)] {
            start()
            work.apps = [AppName(name: "Notes", isRunning: true)]
            let begin = Int(clock.now / .milliseconds(1))
            headStart.pressed()
            headStart.voice(isTalking: true)
            let last = await say(words, from: begin + 300)
            await run(last + 1000)
            // "Notes" comes 200 ms after "open", and the app takes 200 ms to come.
            let expected: Moment? = opens ? .milliseconds(begin + 500 + 250 + 200) : nil
            XCTAssertEqual(work.moment(of: .opened("Notes")), expected, words)
            headStart.voice(isTalking: false)
            await run(last + 1500)
            XCTAssertNotNil(work.moment(of: .opened("Notes")), words)
        }
    }
}
