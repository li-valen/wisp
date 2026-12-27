import HeadStartFakes
import XCTest
@testable import HeadStartCore

/// Holds that end another way than with a question, and connections that fail.
@MainActor
final class EndingTests: HeadStartTestCase {
    private let question = "what is the capital of France"

    func testAnAbandonedHoldTakesBackTheGuessAtOnce() async {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 500)
        headStart.drop()
        await run(last + 501)
        XCTAssertEqual(work.moment(of: .cancelled(question)), .milliseconds(last + 500))
        XCTAssertEqual(headStart.record.abandoned, 1)
        await run(last + 5000)
        XCTAssertTrue(heard.isEmpty)
        XCTAssertEqual(work.entries.suffix(2), [.tookBack(question), .cancelled(question)], "nothing happens after that")
    }

    func testAnotherAppsShortcutSendsNothing() async {
        start()
        headStart.pressed()
        await run(200)
        headStart.drop()
        headStart.heard("one two three four five")
        await run(5000)
        XCTAssertEqual(work.entries, [], "not even a picture")
        XCTAssertEqual(headStart.record, GuessRecord())
    }

    func testCancellingBetweenReleaseAndTranscript() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 600)
        headStart.released()
        await run(last + 700)
        headStart.stopAnswer()
        let settling = Task { try await headStart.settle(on: question) }
        settling.cancel()
        await run(last + 900)
        let result = await settling.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertNotNil(work.moment(of: .cancelled(question)))
        XCTAssertTrue(heard.isEmpty)
        XCTAssertEqual([headStart.record.right, headStart.record.abandoned], [0, 1])
    }

    func testCancellingWhileItWaitsForTheLook() async throws {
        start()
        work.lookTime = .seconds(1)
        headStart.pressed()
        await run(2000)
        headStart.released()
        let settling = Task { try await headStart.settle(on: "hi") }
        await run(2300)
        settling.cancel()
        await run(2301)
        let result = await settling.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertFalse(work.entries.contains(.adopted(1)))
    }

    /// The guess is no longer in any list by then, so nothing else would stop it.
    func testCancellingWhileARightGuessWaitsForTheLookStopsTheRequest() async throws {
        start(reply: { _ in ScriptedWork.Reply(String(repeating: "word ", count: 2000)) })
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 1500)
        headStart.released()
        let settling = Task { try await headStart.settle(on: question) }
        await run(last + 1550)
        settling.cancel()
        await run(last + 1560)
        let result = await settling.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertNotNil(work.moment(of: .cancelled(question)))
        XCTAssertEqual(headStart.record.abandoned, 1)
    }

    /// Something else has dropped the hold, but the user did ask. That must never end without an answer, and the app has a look of its own.
    func testAQuestionWithoutAHoldIsAskedAsAlways() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 600)
        headStart.drop()
        await run(last + 700)
        headStart.released()
        await run(last + 1000)
        let answer = try await headStart.answer(to: question)
        XCTAssertNil(answer)
        XCTAssertNotNil(work.moment(of: .tookBack(question)))
    }

    /// Wisp may still wait for the final words of the last question when the keys go down again.
    func testTwoQuestionsInARowKeepApart() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 400)
        headStart.released()
        await run(last + 500)
        headStart.pressed()
        headStart.heard("of Paris", afterRelease: false)
        let first = Task { try await headStart.settle(on: "What is the capital of France?") }
        await run(last + 700)
        let old = try await first.value
        assertEarly(try XCTUnwrap(old), words: question)
        let again = await say("who wrote this fine book", from: last + 1000)
        let second = try await finish(at: again + 700, with: "Who wrote this fine book?")
        assertEarly(second, words: "who wrote this fine book")
        XCTAssertEqual([headStart.record.right, headStart.record.sent], [2, 2])
    }

    func testStoppingTheAnswerLeavesTheNewHoldAlone() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 100)
        headStart.released()
        await run(last + 200)
        headStart.pressed()
        await run(last + 550)
        headStart.stopAnswer()
        await run(last + 560)
        XCTAssertNotNil(work.moment(of: .cancelled(question)))
        let again = await say("who wrote this fine book", from: last + 1000)
        let settled = try await finish(at: again + 700, with: "Who wrote this fine book?")
        assertEarly(settled, words: "who wrote this fine book")
    }

    /// The keys are down for something else, such as another app's shortcut, while the last question waits for its picture.
    func testANewHoldLeavesTheQuestionBeforeItAlone() async throws {
        for wasGuessed in [false, true] {
            start()
            let begin = Int(clock.now / .milliseconds(1))
            headStart.pressed()
            let last = await say(wasGuessed ? question : "what is this", from: begin + 300)
            await run(last + 1500)
            headStart.released()
            let settling = Task { try await headStart.settle(on: wasGuessed ? question : "what is this") }
            await run(last + 1550)
            headStart.pressed()
            await run(last + 1600)
            headStart.drop()
            await run(last + 1700)
            let found = try await settling.value
            let settled = try XCTUnwrap(found)
            if wasGuessed { assertEarly(settled, words: question) } else { assertFresh(settled) }
            XCTAssertEqual(headStart.record.abandoned, 0)
            XCTAssertEqual(headStart.looksInMemory, 0)
        }
    }

    func testCancellingAReleasedAnswerStopsTheRequest() async throws {
        start(reply: { _ in ScriptedWork.Reply(String(repeating: "word ", count: 2000)) })
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 1500)
        headStart.released()
        await run(last + 1800)
        guard case let .early(answer) = try await answer(to: question) else { return XCTFail("asked anew") }
        let reader = Task { @MainActor in
            for try await _ in answer.pieces {}
        }
        await run(last + 2000)
        reader.cancel()
        try await waitUntil { self.work.moment(of: .cancelled(self.question)) != nil }
    }

    /// Somebody still holds the stream, as the hands do after a step that failed.
    func testAReaderWhoHasSeenEnoughStopsTheRequest() async throws {
        start(reply: { _ in ScriptedWork.Reply(String(repeating: "word ", count: 2000)) })
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 1500)
        headStart.released()
        guard case let .early(answer) = try await answer(to: question) else { return XCTFail("asked anew") }
        await run(last + 1800)
        XCTAssertNil(work.moment(of: .cancelled(question)))
        answer.stop()
        try await waitUntil { self.work.moment(of: .cancelled(self.question)) != nil }
        withExtendedLifetime(answer) {}
    }

    func testAnAnswerNobodyReadsStopsTheRequest() async throws {
        start(reply: { _ in ScriptedWork.Reply(String(repeating: "word ", count: 2000)) })
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 1500)
        headStart.released()
        _ = try await answer(to: question)
        try await waitUntil { self.work.moment(of: .cancelled(self.question)) != nil }
    }

    func testAnewPressTakesBackEverythingOfTheLastOne() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 600)
        headStart.pressed()
        await run(last + 700)
        XCTAssertNotNil(work.moment(of: .cancelled(question)))
        let again = await say("who wrote this fine book", from: last + 1000)
        assertEarly(try await finish(at: again + 1500, with: "Who wrote this fine book?"), words: "who wrote this fine book")
        XCTAssertEqual(heardText, "Answer to who wrote this fine book.\n")
    }

    func testAReplyThatWasTakenBackIsForgotten() {
        let reply = HeldReply<String>()
        reply.hear(.text("Deleting it."))
        reply.discard()
        reply.hear(.text(" Done."))
        reply.end(nil)
        reply.release { _ in XCTFail("something was kept") }
    }

    // MARK: Connection failure

    func testAFailedGuessIsForgottenAndTheQuestionAskedNormally() async throws {
        start(reply: { _ in .failing(Lost(), after: .milliseconds(50)) })
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 1000)
        headStart.heard(question + " and of Spain")
        let settled = try await finish(at: last + 2000, with: question)
        assertFresh(settled)
        XCTAssertEqual(work.asked.count, 1, "no second try in the same hold")
        XCTAssertEqual(headStart.record.failed, 1)
        XCTAssertEqual(headStart.record.wordsChanged, 0)
        XCTAssertEqual(work.entries.filter { $0 == .connect }.count, 1, "the connection is opened again")
        guard case .guess(let error)? = troubles.first else { return XCTFail("the failure was not reported") }
        XCTAssertTrue(error is Lost)
    }

    /// It breaks off while the picture of the release is still being taken, so nobody has seen anything of it yet.
    func testAGuessThatFailsRightBeforeItIsHandedOverIsAskedAnew() async throws {
        start(reply: { _ in .failing(Lost(), after: .milliseconds(1350)) })
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 1500)
        headStart.released()
        assertFresh(try await settle(on: question))
        XCTAssertEqual([headStart.record.failed, headStart.record.right], [1, 0])
    }

    /// Claude has declined, and would again.
    func testARefusalIsHandedOverAsTheAnswer() async throws {
        start(reply: { _ in .failing(Lost(), after: .milliseconds(400)) })
        work.meaning = .answer
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 1000)
        headStart.released()
        guard case let .early(answer) = try await answer(to: question) else { return XCTFail("asked anew") }
        do {
            for try await _ in answer.pieces {}
            XCTFail("the refusal got lost")
        } catch { XCTAssertTrue(error is Lost) }
        XCTAssertEqual(work.asked.count, 1)
        XCTAssertTrue(troubles.isEmpty)
    }

    func testAnAPIThatIsFullIsLeftAloneForAWhile() async throws {
        start(reply: { _ in .failing(Lost(), after: .milliseconds(50)) })
        work.meaning = .turnedAway
        headStart.pressed()
        let last = await say(question, from: 300)
        assertFresh(try await finish(at: last + 1000, with: question))
        XCTAssertFalse(headStart.record.mayGuess)
        XCTAssertEqual([headStart.record.failed, headStart.record.rest], [1, 10])
        headStart.pressed()
        let again = await say(question, from: last + 2000)
        assertFresh(try await finish(at: again + 1000, with: question))
        XCTAssertEqual(work.asked.count, 1)
        XCTAssertEqual(headStart.record.rest, 9)
    }

    func testAFailureAfterTheReleaseReachesTheReader() async throws {
        start(reply: { _ in
            ScriptedWork.Reply(pieces: [.init(at: .milliseconds(760), text: "It is "), .init(at: .seconds(3), text: "")], failure: Lost())
        })
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 1200)
        headStart.released()
        guard case let .early(answer) = try await answer(to: question) else { return XCTFail("asked anew") }
        await run(last + 5000)
        var text = ""
        do {
            for try await piece in answer.pieces { text += piece }
            XCTFail("the failure got lost")
        } catch { XCTAssertTrue(error is Lost) }
        XCTAssertEqual(text, "It is ")
    }

    func testTheStreamHandsOverEverythingInOrder() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 1060)
        headStart.released()
        guard case let .early(answer) = try await answer(to: question) else { return XCTFail("asked anew") }
        XCTAssertEqual(answer.words, question)
        await run(last + 4000)
        var text = ""
        for try await piece in answer.pieces { text += piece }
        XCTAssertEqual(text, "Answer to \(question).\n")
    }

    private func waitUntil(_ isTrue: () -> Bool) async throws {
        for _ in 0..<200 where !isTrue() {
            await clock.settle()
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(isTrue())
    }
}
