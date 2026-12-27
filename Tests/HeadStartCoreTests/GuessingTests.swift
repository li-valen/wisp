import HeadStartFakes
import XCTest
@testable import HeadStartCore

/// Early requests: when they go out, what is seen of them, and when they are dropped.
@MainActor
final class GuessingTests: HeadStartTestCase {
    private let question = "what is the capital of France"

    // MARK: Right guesses

    func testARightGuessIsHeldAndThenReleasedAtOnce() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 1500)
        XCTAssertEqual(work.moment(where: { if case .asked = $0 { return true } else { return false } }), .milliseconds(last + 250))
        XCTAssertTrue(heard.isEmpty)

        let settled = try await finish(at: last + 1500, with: "Um, what is the capital of France?")
        assertEarly(settled, words: question)
        XCTAssertEqual(heardText, "Answer to \(question).\n")
        XCTAssertEqual(heard.first?.at, .milliseconds(last + 1800))
        XCTAssertEqual(work.asked, [question], "asked only once")
        XCTAssertEqual(headStart.record.right, 1)
        XCTAssertEqual(headStart.record.wasted, .none)
    }

    func testTheLookIsRenewedBeforeTheGuessGoesOut() async {
        start()
        headStart.pressed()
        let last = await say("open notes and write", from: 300)
        await run(last + 400)
        guard case let .asked(_, number)? = work.entries.last else { return XCTFail("nothing was asked") }
        XCTAssertEqual(work.moment(of: .look(number)), .milliseconds(last + 130))
        XCTAssertEqual(work.log.last?.at, .milliseconds(last + 280), "as soon as the look is there")
    }

    func testAnEarlyAnswerThatIsLateGoesThroughAsItArrives() async throws {
        start(reply: { ScriptedWork.Reply("Late but right about \($0).\n", firstText: .seconds(3)) })
        headStart.pressed()
        let last = await say(question, from: 300)
        assertEarly(try await finish(at: last + 400, with: question), words: question)
        XCTAssertTrue(heard.isEmpty)
        await run(last + 6000)
        XCTAssertEqual(heard.first?.at, .milliseconds(last + 250 + 3000))
        XCTAssertEqual(heardText, "Late but right about \(question).\n")
        XCTAssertEqual(work.asked.count, 1)
    }

    // MARK: Wrong guesses

    func testOneImportantWordMakesItWrong() async throws {
        start()
        headStart.pressed()
        let last = await say("do delete the draft I wrote", from: 300)
        let settled = try await finish(at: last + 1500, with: "Don't delete the draft I wrote.")
        assertFresh(settled)
        await run(last + 6000)
        XCTAssertTrue(heard.isEmpty)
        XCTAssertNotNil(work.entries.first { $0 == .finished("do delete the draft I wrote") || $0 == .cancelled("do delete the draft I wrote") })
        XCTAssertEqual(headStart.record.wordsChanged, 1)
        XCTAssertEqual(headStart.record.wasted.input, 4000)
        XCTAssertGreaterThan(headStart.record.wasted.output, 1)
    }

    func testACorrectionInMidSentenceIsNeverActedOn() async throws {
        start(reply: { _ in ScriptedWork.Reply("Deleting it.\n@do click e4 deletes\n", firstText: .seconds(2)) })
        headStart.pressed()
        let last = await say("delete the draft in Mail", from: 300)
        await run(last + 900)
        XCTAssertEqual(work.asked, ["delete the draft in Mail"])
        headStart.heard("delete the draft in Mail no wait keep it")
        let settled = try await finish(at: last + 1000, with: "Delete the draft in Mail... no, wait, keep it.")
        assertFresh(settled)
        await run(last + 6000)
        XCTAssertTrue(heard.isEmpty)
        XCTAssertNotNil(work.moment(of: .cancelled("delete the draft in Mail")))
    }

    func testAPauseAndThenMoreWordsGuessesASecondTime() async throws {
        start()
        headStart.pressed()
        await say("open notes and write", from: 300)
        await run(1400)
        XCTAssertEqual(work.asked, ["open notes and write"])
        headStart.heard("open notes and write a list")
        await run(1500)
        headStart.heard("open notes and write a list with milk")
        let settled = try await finish(at: 2400, with: "Open Notes and write a list with milk.")
        assertEarly(settled, words: "open notes and write a list with milk")
        XCTAssertEqual(work.asked, ["open notes and write", "open notes and write a list with milk"])
        XCTAssertNotNil(work.moment(of: .cancelled("open notes and write")))
        XCTAssertEqual([headStart.record.right, headStart.record.wordsChanged], [1, 1])
        XCTAssertFalse(heardText.contains("open notes and write."))
    }

    func testThereAreAtMostTwoGuessesInOneHold() async throws {
        start()
        headStart.pressed()
        for (index, words) in ["one two three four", "one two three four five", "one two three four five six"].enumerated() {
            await run(500 + index * 1000)
            headStart.heard(words)
        }
        await run(4000)
        XCTAssertEqual(work.asked.count, 2)
        assertFresh(try await finish(at: 4000, with: "one two three four five six"))
        XCTAssertEqual(headStart.record.wordsChanged, 2)
    }

    func testAShortMisreadingDoesNotEndARightGuess() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 500)
        headStart.heard("what is the capital of friends")
        await run(last + 600)
        headStart.heard(question)
        assertEarly(try await finish(at: last + 1200, with: question), words: question)
        XCTAssertEqual(work.asked.count, 1)
    }

    func testAGuessIsDroppedSoonAfterTheUserGoesOnTalking() async {
        start()
        headStart.pressed()
        let last = await say("open notes and write", from: 300)
        await run(last + 300)
        for step in 1...20 {
            await run(last + 300 + step * 100)
            headStart.heard("open notes and write" + String(repeating: " more", count: step))
        }
        XCTAssertEqual(work.moment(of: .cancelled("open notes and write")), .milliseconds(last + 400 + 400))
    }

    func testAGuessAboutAnotherScreenIsWrong() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 600)
        work.screen = work.screen.with(front: "2/7")
        assertFresh(try await finish(at: last + 700, with: question))
        XCTAssertEqual(headStart.record.screenChanged, 1)
    }

    func testThePointerOnlyCountsWhenTheWordsMayMeanIt() async throws {
        for (words, isRight) in [("what does this button do", false), (question, true)] {
            start()
            let begin = Int(clock.now / .milliseconds(1))
            headStart.pressed()
            let last = await say(words, from: begin + 300)
            await run(last + 600)
            work.screen = work.screen.with(pointer: CGPoint(x: 300, y: 300))
            _ = try await finish(at: last + 700, with: words)
            XCTAssertEqual(headStart.record.right, isRight ? 1 : 0, words)
        }
    }

    func testAnOldGuessIsNotUsed() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        assertFresh(try await finish(at: last + 12_000, with: question))
        XCTAssertEqual(headStart.record.screenChanged, 1)
    }
}
