import XCTest
@testable import WispHandsCore

final class HandsRestTests: XCTestCase {
    private let rest = HandsRest()

    func testNoStepBeginsWhileTheyRest() async throws {
        let done = await rest.unlessOn(for: .key(KeyChord(.character("a")))) { "done" }
        XCTAssertEqual(done, "done")
        rest.isOn = true
        let isDone = await rest.unlessOn(for: .key(KeyChord(.character("a")))) { "done" }
        XCTAssertNil(isDone)
    }

    /// Something else may use the mouse once the step under way is finished, or waits in the middle of its text. An app that opens is in nobody's way.
    func testWhenTheyAreAtRest() async throws {
        for (command, waits, isInTheWay) in [
            (HandCommand.key(KeyChord(.character("a"))), false, true), (.type(text: "Milk", into: nil), true, false), (.open("Notes"), false, false),
        ] {
            let rest = HandsRest(), begun = expectation(description: "it has begun")
            let step = Task {
                try await rest.unlessOn(for: command) {
                    begun.fulfill()
                    try await Task.sleep(for: .milliseconds(100))
                    if waits { try await rest.waits {} } else { try await Task.sleep(for: .milliseconds(400)) }
                }
            }
            await fulfillment(of: [begun], timeout: 5)
            rest.isOn = true
            let begin = ContinuousClock.now
            try await rest.isAtRest()
            let time = begin.duration(to: .now)
            if isInTheWay { XCTAssertGreaterThan(time, .milliseconds(400), "\(command)") } else { XCTAssertLessThan(time, .milliseconds(350), "\(command)") }
            rest.isOn = false
            _ = try await step.value
        }
    }

    /// They have said something else, so nothing that waits goes on, and no step begins.
    func testNothingGoesOnOnceTheyHaveSpoken() async throws {
        rest.isOn = true
        let gate = InputGate(poster: RecordingPoster(), rest: rest)
        let waiting = Task { try await rest.isOver {} }, typing = Task { try await gate.waitsForRest() }
        try await Task.sleep(for: .milliseconds(50))
        (rest.breaksOff, rest.isOn) = (true, false)
        do {
            try await waiting.value
            XCTFail("It goes on")
        } catch { XCTAssertTrue(error is TheySpoke, "\(error)") }
        await assertThrows(HandsFailure.theySpoke) { try await typing.value }
        await assertThrows(HandsFailure.theySpoke) { try await gate.waitsForRest() }
        let done = await rest.unlessOn(for: .key(KeyChord(.character("a")))) { "done" }
        XCTAssertNil(done)
        rest.breaksOff = false
        try await gate.waitsForRest()
    }

    func testAStopEndsTheWait() async throws {
        rest.isOn = true
        await assertThrows(HandsStopped(reason: .escape)) { try await self.rest.isOver { throw HandsStopped(reason: .escape) } }
    }

    /// In a loan their keys are held back, and that cannot last.
    func testATextInALoanIsFinished() async throws {
        let gate = InputGate(poster: RecordingPoster(), rest: rest)
        rest.isOn = true
        gate.lend { true }
        try await gate.waitsForRest()
        gate.lend(while: nil)
        let waiting = Task { try await gate.waitsForRest() }
        try await Task.sleep(for: .milliseconds(50))
        try gate.stop(.escape)
        await assertThrows(HandsStopped(reason: .escape)) { try await waiting.value }
    }
}
