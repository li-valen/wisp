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
        XCTAssertEqual(work.entries.last, .cancelled(question), "nothing happens after that")
    }

    func testAnotherAppsShortcutSendsNothing() async {
        start()
        headStart.pressed()
        await run(200)
        headStart.drop()
        headStart.heard("one two three four five")
        await run(5000)
        XCTAssertEqual(work.entries, [.connect, .voice, .look(1)])
        XCTAssertEqual(headStart.record, GuessRecord())
    }

    func testCancellingBetweenReleaseAndTranscript() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 600)
        headStart.released()
        await run(last + 700)
        headStart.drop()
        await run(last + 900)
        do {
            _ = try await headStart.settle(on: question)
            XCTFail("it was cancelled")
        } catch { XCTAssertTrue(error is CancellationError) }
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
        headStart.drop()
        await run(2301)
        let result = await settling.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
    }

    func testCancellingAReleasedAnswerStopsTheRequest() async throws {
        start(reply: { _ in ScriptedWork.Reply(String(repeating: "word ", count: 2000)) })
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 1500)
        headStart.released()
        await run(last + 1800)
        guard case let .early(answer) = try await headStart.answer(to: question) else { return XCTFail("asked anew") }
        let reader = Task { @MainActor in
            for try await _ in answer.pieces {}
        }
        await run(last + 2000)
        reader.cancel()
        try await waitUntil { self.work.moment(of: .cancelled(self.question)) != nil }
    }

    func testAnAnswerNobodyReadsStopsTheRequest() async throws {
        start(reply: { _ in ScriptedWork.Reply(String(repeating: "word ", count: 2000)) })
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 1500)
        headStart.released()
        _ = try await headStart.answer(to: question)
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
        let reply = HeldReply()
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
        XCTAssertEqual(work.entries.filter { $0 == .connect }.count, 2, "the connection is opened again")
        guard case .guess(let error)? = troubles.first else { return XCTFail("the failure was not reported") }
        XCTAssertTrue(error is Lost)
    }

    func testAFailureAfterTheReleaseReachesTheReader() async throws {
        start(reply: { _ in
            ScriptedWork.Reply(pieces: [.init(at: .milliseconds(760), text: "It is "), .init(at: .seconds(3), text: "")], failure: Lost())
        })
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 1200)
        headStart.released()
        guard case let .early(answer) = try await headStart.answer(to: question) else { return XCTFail("asked anew") }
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
        guard case let .early(answer) = try await headStart.answer(to: question) else { return XCTFail("asked anew") }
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
