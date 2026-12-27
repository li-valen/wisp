import HeadStartFakes
import XCTest
@testable import HeadStartCore

/// Looking ahead between two turns of a task, while Claude may still be writing.
@MainActor
final class TurnOverlapTests: XCTestCase {
    private let clock = VirtualClock()
    private var turn: ScriptedTurn!

    private func overlap(isOn: Bool = true) -> TurnOverlap<Int> {
        turn = ScriptedTurn(clock: clock)
        return turn.overlap(isOn: isOn)
    }

    private func run(_ milliseconds: Int) async { await clock.run(until: .milliseconds(milliseconds)) }

    /// When the look for the next turn was there, and which one it was.
    private func nextLook(_ overlap: TurnOverlap<Int>) async throws -> (at: Moment, number: Int) {
        let looking = Task { (number: try await overlap.nextLook(), at: clock.now) }
        await clock.run(until: clock.now + .seconds(5))
        let result = try await looking.value
        return (result.at, result.number)
    }

    func testTheLookIsReadyWhenTheReplyEnds() async throws {
        let overlap = overlap()
        overlap.stepLanded()
        await run(400)
        overlap.replyEnded()
        let next = try await nextLook(overlap)
        XCTAssertEqual(next.at, .milliseconds(400))
        XCTAssertEqual(turn.looks, [.zero])
    }

    func testSwitchedOffItLooksAfterTheReplyAndTheSettling() async throws {
        let overlap = overlap(isOn: false)
        turn.settlesAt = .milliseconds(120)
        overlap.stepLanded()
        await run(50)
        overlap.replyEnded()
        let next = try await nextLook(overlap)
        XCTAssertEqual(next.at, .milliseconds(120 + 150))
        XCTAssertEqual(turn.looks, [.milliseconds(120)])
    }

    func testAReplyThatEndedEarlierStillLooksWhileTheScreenSettles() async throws {
        let overlap = overlap()
        overlap.replyEnded()
        turn.settlesAt = .milliseconds(120)
        overlap.stepLanded()
        let next = try await nextLook(overlap)
        XCTAssertEqual(next.at, .milliseconds(150))
    }

    func testAScreenThatChangedMeanwhileIsLookedAtAgain() async throws {
        let overlap = overlap()
        overlap.replyEnded()
        turn.settlesAt = .milliseconds(220)
        overlap.stepLanded()
        await run(100)
        turn.lastChange = .milliseconds(100)
        let next = try await nextLook(overlap)
        XCTAssertEqual(next.number, 2)
        XCTAssertEqual(turn.looks, [.zero, .milliseconds(220)])
        XCTAssertEqual(next.at, .milliseconds(370), "no later than without looking ahead")
    }

    func testAChangeAfterTheLookVoidsIt() async throws {
        let overlap = overlap()
        overlap.stepLanded()
        await run(300)
        turn.lastChange = .milliseconds(300)
        await run(500)
        overlap.replyEnded()
        let next = try await nextLook(overlap)
        XCTAssertEqual(next.number, 2)
    }

    func testAnotherStepVoidsTheLook() async throws {
        let overlap = overlap()
        overlap.stepLanded()
        await run(200)
        overlap.stepBegins()
        await run(230)
        overlap.stepLanded()
        overlap.replyEnded()
        let next = try await nextLook(overlap)
        XCTAssertEqual(next.number, 2)
        XCTAssertEqual(next.at, .milliseconds(380))
    }

    func testAnOldLookIsTakenAgain() async throws {
        let overlap = overlap()
        overlap.stepLanded()
        await run(4000)
        overlap.replyEnded()
        let next = try await nextLook(overlap)
        XCTAssertEqual(next.number, 2)
    }

    func testAFailedLookAheadIsTriedAgainAndThenThrown() async throws {
        let overlap = overlap()
        turn.failure = ScriptedTurn.Lost()
        overlap.stepLanded()
        await run(200)
        turn.failure = nil
        overlap.replyEnded()
        let next = try await nextLook(overlap)
        XCTAssertEqual(next.number, 2)

        turn.failure = ScriptedTurn.Lost()
        overlap.stepLanded()
        do {
            _ = try await nextLook(overlap)
            XCTFail("the look failed")
        } catch { XCTAssertTrue(error is ScriptedTurn.Lost) }
    }

    func testStoppingEndsTheWait() async throws {
        let overlap = overlap()
        overlap.replyEnded()
        turn.settlesAt = .seconds(2)
        overlap.stepLanded()
        let looking = Task { try await overlap.nextLook() }
        await run(100)
        overlap.stop()
        looking.cancel()
        await run(101)
        let result = await looking.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertLessThan(clock.now, .seconds(1))
    }

    func testTheConnectionIsOpenedAgainAfterALongSilence() async throws {
        let overlap = overlap()
        overlap.stepLanded()
        XCTAssertEqual(turn.connections, 0, "the reply is still using it")
        overlap.replyEnded()
        await run(30_000)
        overlap.stepLanded()
        XCTAssertEqual(turn.connections, 1)
    }
}
