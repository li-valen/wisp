import HeadStartFakes
import XCTest
@testable import HeadStartCore

/// A recognizer that knows how much it has read saves the wait for the words to rest.
@MainActor
final class SettledWordsTests: HeadStartTestCase {
    private let question = "what does this button do"

    func testWordsThatHaveSettledGoOutAtOnce() async throws {
        start()
        headStart.pressed()
        headStart.voice(quietFor: nil)
        let last = await say(question, from: 400)
        headStart.settled()
        await run(last + Int(work.lookTime / .milliseconds(1)) + 20)
        XCTAssertEqual(work.asked, [question], "it only had to look at the screen")
        assertEarly(try await finish(at: last + 400, with: question + "?"), words: question)
    }

    func testMoreWordsMakeItAnotherQuestion() async throws {
        start()
        headStart.pressed()
        headStart.voice(quietFor: nil)
        let last = await say(question, from: 400)
        headStart.settled()
        await run(last + 300)
        let more = question + " and that one"
        headStart.heard(more)
        XCTAssertEqual(work.asked, [question])
        await run(last + 400)
        XCTAssertEqual(work.asked, [question], "the new words have not settled yet")
        headStart.settled()
        await run(last + 600)
        XCTAssertEqual(work.asked, [question, more])
        assertEarly(try await finish(at: last + 900, with: more), words: more)
    }

    /// Two in vain are the most that one hold may cost.
    func testNoThirdQuestionGoesOut() async throws {
        start()
        headStart.pressed()
        await run(400)
        var said = "please look at this picture"
        for word in ["first", "second", "third", "fourth"] {
            said += " " + word
            headStart.heard(said)
            headStart.settled()
            await run(Int(clock.now / .milliseconds(1)) + 400)
        }
        XCTAssertEqual(work.asked.count, 2)
    }

    /// Such a recognizer tells the last words only after the release, all at once. Until then nobody knows that they are missing.
    func testHalfAQuestionDoesNotGoOutAfterTheReleaseEither() async throws {
        start()
        work.tellsSettled = true
        headStart.pressed()
        headStart.voice(quietFor: nil)
        let last = await say("how long does it take to", from: 400)
        headStart.voice(quietFor: .milliseconds(100))
        await run(last + 100)
        headStart.released()
        await run(last + 2500)
        XCTAssertEqual(work.asked, [], "the last word is missing, however long it takes")
        let all = "how long does it take to Springfield"
        headStart.heard(all, afterRelease: true)
        assertFresh(try await settle(on: all))
        XCTAssertEqual(work.asked, [])
    }

    func testWordsThatHadSettledGoOutOnceAndNeverAgain() async throws {
        start()
        work.tellsSettled = true
        headStart.pressed()
        headStart.voice(quietFor: nil)
        let last = await say(question, from: 400)
        headStart.voice(quietFor: .milliseconds(150))
        headStart.settled()
        await run(last + 20)
        headStart.released()
        headStart.settled()
        await run(last + 400)
        headStart.heard(question + "?", afterRelease: true)
        assertEarly(try await settle(on: question + "?"), words: question)
        XCTAssertEqual(work.asked, [question])
    }

    /// Early ones rest after too many that were wrong. The one after the release is counted for itself, and settled words are whole.
    func testSettledWordsGoOutWithThePictureOfTheReleaseWhileEarlyOnesRest() async throws {
        start(record: (1...6).reduce(GuessRecord()) { record, _ in record.judging([.wordsChanged]) })
        work.tellsSettled = true
        headStart.pressed()
        headStart.voice(quietFor: nil)
        let last = await say(question, from: 400)
        headStart.settled()
        await run(last + 500)
        XCTAssertEqual(work.asked, [])
        assertEarly(try await finish(at: last + 600, with: question), words: question)
        XCTAssertLessThanOrEqual(asked(question) ?? .seconds(9), .milliseconds(last + 600) + work.lookTime + .milliseconds(5))
    }

    func testAQuickTapIsStillNoQuestion() async {
        start()
        headStart.pressed()
        await run(50)
        headStart.heard(question)
        headStart.settled()
        await run(300)
        XCTAssertEqual(work.asked, [])
    }

    func testWhatWispAnswersItselfStaysHere() async {
        start()
        work.leaves = { _ in .none }
        headStart.pressed()
        await say("scroll down to the very end", from: 400)
        headStart.settled()
        await run(3000)
        XCTAssertEqual(work.asked, [])
    }

    func testAnAppComesForwardAtTheEndOfItsName() async {
        start()
        work.apps = [AppName(name: "Notes", isRunning: true)]
        headStart.pressed()
        headStart.voice(quietFor: nil)
        let last = await say("open notes", from: 400)
        headStart.settled()
        await run(last + Int(work.openTime / .milliseconds(1)) + 20)
        XCTAssertNotNil(work.moment { if case .opened = $0 { return true } else { return false } })
    }
}
