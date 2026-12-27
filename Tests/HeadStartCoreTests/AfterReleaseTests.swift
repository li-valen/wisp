import HeadStartFakes
import XCTest
@testable import HeadStartCore

/// People mostly let go right after the last word. Until the transcript is final, Wisp would only wait.
@MainActor
final class AfterReleaseTests: HeadStartTestCase {
    private let question = "what is the capital of France"

    func testAfterAFastReleaseTheQuestionGoesOutAsSoonAsTheWordsHaveRested() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        let settled = try await finish(at: last + 100, with: "What is the capital of France?")
        assertEarly(settled, words: question)
        XCTAssertEqual(asked(question), .milliseconds(last + 250))
        XCTAssertGreaterThan(look(of: settled).takenAt, .milliseconds(last + 100 - 500), "a look that is still fresh will do")
        XCTAssertEqual(headStart.record.right, 1)
    }

    func testWordsThatComeAfterTheReleaseCount() async throws {
        start()
        headStart.pressed()
        await say("delete the draft in Mail", from: 300)
        await run(1300)
        headStart.released()
        await run(1340)
        headStart.heard("delete the draft in Mail no wait keep it")
        await run(1700)
        XCTAssertEqual(work.asked, ["delete the draft in Mail no wait keep it"], "nothing without the last words")
        let settled = try await settle(on: "Delete the draft in Mail. No, wait, keep it.")
        assertEarly(settled, words: "delete the draft in Mail no wait keep it")
    }

    func testAWrongOneCostsNoTime() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        let settled = try await finish(at: last + 100, with: "What is the capital of Friesland?")
        assertFresh(settled)
        XCTAssertEqual(clock.now, .milliseconds(last + 400))
        XCTAssertEqual(headStart.record.wordsChanged, 1)
        XCTAssertNotNil(work.moment(of: .cancelled(question)) ?? work.moment(of: .finished(question)))
    }

    func testThePointerMayMoveAfterTheRelease() async throws {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 100)
        headStart.released()
        work.screen = work.screen.with(pointer: CGPoint(x: 500, y: 500), inputs: 3)
        let settled = try await finish(at: last + 150, with: question)
        assertEarly(settled, words: question)
        XCTAssertEqual(work.asked.count, 1)
    }

    func testNoWordsMeansThatItIsTakenBack() async {
        start()
        headStart.pressed()
        let last = await say(question, from: 300)
        await run(last + 100)
        headStart.released()
        await run(last + 300)
        headStart.drop()
        await run(last + 301)
        XCTAssertNotNil(work.moment(of: .cancelled(question)))
        XCTAssertEqual(headStart.record.abandoned, 1)
    }
}
