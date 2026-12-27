import HeadStartFakes
import XCTest
@testable import HeadStartCore

/// An early question that is still being put together when the final words come. Nothing went out, so nothing was wrong and nothing was paid for.
@MainActor
final class UnsentGuessTests: HeadStartTestCase {
    private let question = "what is the capital of France"

    func testAGuessThatNeverWentOutIsNoMiss() async throws {
        start()
        work.requestTime = .seconds(2)
        headStart.pressed()
        let last = await say(question, from: 300)
        let settled = try await finish(at: last + 700, with: question)
        assertFresh(settled)
        XCTAssertEqual(work.asked, [])
        XCTAssertEqual(headStart.record, GuessRecord(), "neither right nor wrong")
        await run(last + 5000)
        XCTAssertEqual(work.asked, [], "and it does not go out later")
    }

    func testTheSameWithOtherWordsOrWithoutAQuestion() async throws {
        start()
        work.requestTime = .seconds(2)
        headStart.pressed()
        var last = await say(question, from: 300)
        await run(last + 600)
        headStart.heard(question + " and of Spain")
        assertFresh(try await finish(at: last + 700, with: question + " and of Spain"))
        XCTAssertEqual(headStart.record, GuessRecord())
        headStart.pressed()
        last = await say(question, from: last + 6000)
        await run(last + 600)
        headStart.drop()
        XCTAssertEqual(headStart.record, GuessRecord())
        XCTAssertEqual(work.asked, [])
    }

    /// Eight of these in a row must not switch the head start off for a while.
    func testManyOfThemStartNoRest() async throws {
        start()
        work.requestTime = .seconds(2)
        for round in 0 ..< 8 {
            headStart.pressed()
            let last = await say(question, from: round * 10_000 + 300)
            assertFresh(try await finish(at: last + 700, with: question))
        }
        XCTAssertTrue(headStart.record.mayGuess)
        XCTAssertEqual(headStart.record.sent, 0)
    }
}
