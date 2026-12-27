import HeadStartFakes
import XCTest
@testable import HeadStartCore

/// Looking ahead between two turns of a task, while the screen still settles.
@MainActor
final class TurnOverlapTests: XCTestCase {
    private let clock = VirtualClock()
    private var turn: ScriptedTurn!

    private func overlap(isOn: Bool = true) -> TurnOverlap<Int> {
        turn = ScriptedTurn(clock: clock)
        return turn.overlap(isOn: isOn)
    }

    private func run(_ milliseconds: Int) async { await clock.run(until: .milliseconds(milliseconds)) }

    /// A step that the app reports, and that lands 60 ms later. The screen is quiet after 120.
    private func step(_ overlap: TurnOverlap<Int>, isLast: Bool = true, isReported: Bool = true) async {
        overlap.stepBegins()
        let begun = clock.now
        turn.settlesAt = begun + .milliseconds(120)
        await clock.run(until: begun + .milliseconds(10))
        if isReported { turn.lastChange = clock.now }
        await clock.run(until: begun + .milliseconds(60))
        overlap.stepLanded(isLast: isLast)
    }

    /// When the look for the next turn was there, and which one it was.
    private func nextLook(_ overlap: TurnOverlap<Int>) async throws -> (at: Moment, number: Int) {
        let looking = Task { (number: try await overlap.nextLook(), at: clock.now) }
        await clock.run(until: clock.now + .seconds(5))
        let result = try await looking.value
        return (result.at, result.number)
    }

    // MARK: Being early

    func testTheLookBeginsWhileTheScreenSettles() async throws {
        let overlap = overlap()
        overlap.replyEnded()
        await step(overlap)
        let next = try await nextLook(overlap)
        XCTAssertEqual(next.at, .milliseconds(60 + 150), "instead of 120 + 150")
        XCTAssertEqual(turn.looks, [.milliseconds(60)])
        XCTAssertEqual(turn.adopted, [1])
    }

    /// The next step may be half written, and reading the list would hold it up.
    func testWhileClaudeStillWritesNothingIsLookedAt() async throws {
        let overlap = overlap()
        await step(overlap)
        await run(400)
        XCTAssertEqual(turn.looks, [])
        overlap.replyEnded()
        let next = try await nextLook(overlap)
        XCTAssertEqual(next.at, .milliseconds(550), "as without looking ahead")
        XCTAssertEqual(turn.looks, [.milliseconds(400)])
    }

    func testAReplyThatEndsWhileItStillWaitsForAStepLooksAtOnce() async throws {
        let overlap = overlap()
        await step(overlap)
        await run(100)
        overlap.replyEnded()
        let next = try await nextLook(overlap)
        XCTAssertEqual(next.at, .milliseconds(250))
    }

    func testSwitchedOffItLooksAfterTheReplyAndTheSettling() async throws {
        let overlap = overlap(isOn: false)
        await step(overlap)
        overlap.replyEnded()
        let next = try await nextLook(overlap)
        XCTAssertEqual(next.at, .milliseconds(120 + 150))
        XCTAssertEqual(turn.looks, [.milliseconds(120)])
        XCTAssertEqual(turn.adopted, [1])
    }

    // MARK: Not trusting it

    /// A page, a canvas or a game often reports nothing, so nobody knows whether the step has shown its result yet.
    func testAnAppThatReportsNothingIsLookedAtWhenTheReplyHasEnded() async throws {
        for (lastChange, end) in [(Moment?.none, 450), (.milliseconds(-100), 450), (.milliseconds(-100), 1200)] {
            let overlap = overlap()
            let begin = clock.now
            turn.lastChange = lastChange
            await step(overlap, isReported: false)
            await clock.run(until: begin + .milliseconds(end))
            overlap.replyEnded()
            let next = try await nextLook(overlap)
            XCTAssertEqual(turn.looks.last, begin + .milliseconds(end))
            XCTAssertEqual(next.at, begin + .milliseconds(end + 150), "as without looking ahead")
            XCTAssertEqual(turn.adopted, [next.number])
        }
    }

    func testAChangeAfterTheLookVoidsIt() async throws {
        let overlap = overlap()
        await step(overlap)
        await run(400)
        turn.lastChange = .milliseconds(400)
        await run(500)
        overlap.replyEnded()
        let next = try await nextLook(overlap)
        XCTAssertEqual(turn.looks.last, .milliseconds(500))
        XCTAssertEqual(next.at, .milliseconds(650))
    }

    func testAnOldLookIsTakenAgain() async throws {
        let overlap = overlap()
        await step(overlap)
        await run(700)
        overlap.replyEnded()
        let next = try await nextLook(overlap)
        XCTAssertEqual(next.at, .milliseconds(850))
    }

    func testAFailedLookAheadIsTriedAgainAndThenThrown() async throws {
        let overlap = overlap()
        turn.failure = ScriptedTurn.Lost()
        overlap.replyEnded()
        await step(overlap)
        await run(350)
        turn.failure = nil
        let next = try await nextLook(overlap)
        XCTAssertEqual(next.number, 2)

        turn.failure = ScriptedTurn.Lost()
        await step(overlap)
        do {
            _ = try await nextLook(overlap)
            XCTFail("the look failed")
        } catch { XCTAssertTrue(error is ScriptedTurn.Lost) }
        XCTAssertEqual(turn.adopted, [2])
    }

    // MARK: Never in the way

    /// Whatever the look, the settling and the change take, it is there no later than without looking ahead.
    func testItIsNeverLaterThanWithoutLookingAhead() async throws {
        for look in [100, 150, 300] {
            for settling in [60, 150, 220, 400] {
                for change in [nil, 30, 90, settling - 10] as [Int?] {
                    for ends in [0, 40, 250, 700] {
                        let early = try await time(look: look, settling: settling, change: change, ends: ends, isOn: true)
                        let plain = try await time(look: look, settling: settling, change: change, ends: ends, isOn: false)
                        let times = "look \(look), settling \(settling), change \(change ?? -1), ends \(ends)"
                        XCTAssertLessThanOrEqual(early, plain, times)
                    }
                }
            }
        }
    }

    /// From the landing of the last step to the next look. The change comes so long after the landing, if it does.
    private func time(look: Int, settling: Int, change: Int?, ends: Int, isOn: Bool) async throws -> Duration {
        let overlap = overlap(isOn: isOn)
        let begin = clock.now
        overlap.stepBegins()
        turn.lastChange = begin
        (turn.lookTime, turn.settlesAt) = (.milliseconds(look), begin + .milliseconds(settling))
        overlap.stepLanded(isLast: true)
        let news = Task {
            guard let change else { return }
            try await clock.sleep(until: begin + .milliseconds(change))
            turn.lastChange = clock.now
        }
        await clock.run(until: begin + .milliseconds(ends))
        overlap.replyEnded()
        let next = try await nextLook(overlap)
        try await news.value
        return next.at - begin
    }

    func testStepsThatAreWaitingAreNotHeldUpByALook() async throws {
        let overlap = overlap()
        overlap.replyEnded()
        for number in 1...8 {
            await step(overlap, isLast: number == 8)
            // It takes a moment until the next one is on its way.
            await clock.settle()
        }
        _ = try await nextLook(overlap)
        XCTAssertEqual(turn.looks.count, 1)
    }

    func testNoLookBeginsWhileClaudeIsWritingTheNextStep() async throws {
        let overlap = overlap()
        for _ in 1...5 {
            await step(overlap)
            await clock.run(until: clock.now + .milliseconds(90))
        }
        XCTAssertTrue(turn.looks.isEmpty)
    }

    func testATurnWithoutAStepLooksOnce() async throws {
        let overlap = overlap()
        overlap.replyEnded()
        let next = try await nextLook(overlap)
        XCTAssertEqual(next.at, .milliseconds(150))
        XCTAssertEqual(turn.looks.count, 1)
    }

    func testStoppingEndsTheWait() async throws {
        let overlap = overlap()
        overlap.replyEnded()
        await step(overlap)
        turn.settlesAt = .seconds(2)
        let looking = Task { try await overlap.nextLook() }
        await run(100)
        overlap.stop()
        looking.cancel()
        await run(101)
        let result = await looking.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertLessThan(clock.now, .seconds(1))
        XCTAssertTrue(turn.adopted.isEmpty)
    }

    func testTheConnectionIsOpenedAgainAfterALongSilence() async throws {
        let overlap = overlap()
        await step(overlap)
        XCTAssertEqual(turn.connections, 0, "the reply is still using it")
        overlap.replyEnded()
        await run(30_000)
        overlap.stepLanded(isLast: false)
        XCTAssertEqual(turn.connections, 1)
    }
}
