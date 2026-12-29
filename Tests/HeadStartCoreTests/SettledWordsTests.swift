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
