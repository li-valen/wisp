import HeadStartFakes
import XCTest
@testable import HeadStartCore

/// What the question is about is the screen as it is when the keys go up.
@MainActor
final class ScreenChangeTests: HeadStartTestCase {
    private let question = "what is the capital of France"
    private let there = CGPoint(x: 300, y: 300)

    // MARK: The pointer

    /// The live words lag behind the voice, so at the release nobody knows yet what they will be about.
    func testAShortHoldGetsThePointerWhereItIsAtTheRelease() async throws {
        start()
        headStart.pressed()
        await run(400)
        work.screen = work.screen.with(pointer: there)
        let settled = try await finish(at: 600, with: "What's this?")
        assertFresh(settled)
        XCTAssertEqual(look(of: settled).takenAt, .milliseconds(600))
    }

    func testThePointerThatMovedInTheLastMomentCountsWhateverTheLiveWordsAre() async throws {
        start()
        headStart.pressed()
        let last = await say("can you explain what", from: 300)
        await run(last + 300)
        work.screen = work.screen.with(pointer: there)
        let settled = try await finish(at: last + 350, with: "Can you explain what this is?")
        XCTAssertEqual(look(of: settled).takenAt, .milliseconds(last + 350))
    }

    func testAHandThatTremblesChangesNothing() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 600)
        work.screen = work.screen.with(pointer: CGPoint(x: 6, y: 6))
        assertEarly(try await finish(at: last + 700, with: question), words: question)
        XCTAssertEqual(work.asked.count, 1)
    }

    /// No word in these says that they are about the pointer.
    func testAnyQuestionMayBeAboutThePointer() async throws {
        for words in ["what am I pointing at", "what button am I hovering over", "click the one under my arrow"] {
            start()
            let begin = Int(clock.now / .milliseconds(1))
            headStart.pressed()
            let last = await say(words, from: begin + 300)
            await run(last + 900)
            XCTAssertEqual(work.asked, [words])
            work.screen = work.screen.with(pointer: there)
            let settled = try await finish(at: last + 1100, with: words)
            XCTAssertGreaterThanOrEqual(look(of: settled).takenAt, .milliseconds(last + 900), words)
            XCTAssertEqual(headStart.record.screenChanged, 1, words)
        }
    }

    func testItWaitsUntilThePointerHasComeToRest() async throws {
        start()
        headStart.pressed()
        let words = "what does this button do"
        let last = await say(words, from: 300)
        for step in 1...10 {
            await run(last + step * 100)
            work.screen = work.screen.with(pointer: CGPoint(x: step * 40, y: 0))
        }
        XCTAssertTrue(work.asked.isEmpty)
        let looks = work.log.filter { if case .look = $0.entry { return $0.at > .milliseconds(last + 100) } else { return false } }
        XCTAssertTrue(looks.isEmpty, "a picture would be out of date at once")
        let settled = try await finish(at: last + 3000, with: words)
        assertEarly(settled, words: words)
        let sentAt = try XCTUnwrap(asked(words))
        XCTAssertGreaterThan(sentAt, .milliseconds(last + 1000))
        XCTAssertLessThan(sentAt, .milliseconds(last + 1000 + 2 * 250 + 150 + 10))
    }

    func testAGuessThatIsOutOfDateIsStoppedAndTriedOnceMore() async throws {
        start(reply: { _ in ScriptedWork.Reply(String(repeating: "word ", count: 2000)) })
        headStart.pressed()
        let last = await say("what does this button do", from: 300)
        await run(last + 500)
        work.screen = work.screen.with(pointer: there)
        let settled = try await finish(at: last + 2500, with: "what does this button do")
        assertEarly(settled, words: "what does this button do")
        XCTAssertGreaterThan(look(of: settled).takenAt, .milliseconds(last + 500))
        XCTAssertLessThanOrEqual(try XCTUnwrap(work.moment(of: .cancelled("what does this button do"))), .milliseconds(last + 750))
        XCTAssertEqual([headStart.record.screenChanged, headStart.record.right], [1, 1])
        XCTAssertEqual(work.asked.count, 2)
    }

    func testAPictureThatFailsIsNotTriedAgainAndAgain() async {
        start()
        work.lookFailure = Lost()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 300)
        let failures = troubles.count
        XCTAssertGreaterThan(failures, 1, "at the press, and again for the guess")
        await run(last + 9000)
        XCTAssertEqual(troubles.count, failures)
        XCTAssertTrue(work.asked.isEmpty)
    }

    // MARK: The window

    func testAGuessAboutAnotherWindowIsAskedAnewWithTheRightOne() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 600)
        work.screen = work.screen.with(front: "2/7")
        let settled = try await finish(at: last + 700, with: question)
        assertEarly(settled, words: question)
        XCTAssertEqual(look(of: settled).takenAt, .milliseconds(last + 700))
        XCTAssertEqual([headStart.record.screenChanged, headStart.record.right], [1, 1])
        XCTAssertNotNil(work.moment(of: .cancelled(question)) ?? work.moment(of: .finished(question)))
    }

    /// A page finishes loading, or a terminal goes on printing. No window, click or pointer has moved.
    func testAGuessIsWrongIfTheContentChangedByItself() async throws {
        start()
        work.content = "half a page"
        headStart.pressed()
        let last = await say("click the first search result", from: 300)
        await run(last + 600)
        work.content = "a page"
        let settled = try await finish(at: last + 2000, with: "Click the first search result.")
        assertFresh(settled)
        XCTAssertEqual(look(of: settled).content, "a page")
        XCTAssertEqual([headStart.record.screenChanged, headStart.record.right], [1, 0])
        await run(last + 9000)
        XCTAssertTrue(heard.isEmpty)
    }

    /// Without a picture of the release nobody can tell.
    func testAGuessThatCannotBeCheckedIsNotUsed() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 1000)
        work.lookFailure = Lost()
        do {
            _ = try await finish(at: last + 1500, with: question)
            XCTFail("the look failed")
        } catch { XCTAssertTrue(error is Lost) }
        XCTAssertEqual([headStart.record.right, headStart.record.screenChanged], [0, 1])
        XCTAssertFalse(work.entries.contains { if case .adopted = $0 { return true } else { return false } })
    }

    // MARK: Another app's shortcut

    /// The app hears of another key up to 200 ms late. Nothing may leave the Mac in between.
    func testNothingIsSentOnceAnotherKeyIsDown() async {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 200)
        work.keyPresses += 1
        await run(last + 2000)
        XCTAssertTrue(work.asked.isEmpty)
        XCTAssertEqual(headStart.looksInMemory, 0)
    }

    func testNoAppIsOpenedOnceAnotherKeyIsDown() async {
        start()
        work.apps = [AppName(name: "Notes", isRunning: true)]
        headStart.pressed()
        let last = await say("open notes", from: 300)
        await run(last + 200)
        work.keyPresses += 1
        await run(last + 2000)
        XCTAssertNil(work.moment(of: .opened("Notes")))
    }

    func testTypingAfterTheReleaseIsNoShortcut() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 100)
        headStart.released()
        work.keyPresses += 5
        await run(last + 400)
        assertEarly(try await settle(on: question), words: question)
    }
}
