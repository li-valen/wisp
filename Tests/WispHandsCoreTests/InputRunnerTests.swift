import CoreGraphics
import XCTest
@testable import WispHandsCore

final class InputRunnerTests: XCTestCase {
    private struct Broken: Error {}

    private let start = CGPoint(x: 10, y: 20)
    private let end = CGPoint(x: 90, y: 20)

    private func drag() -> [InputStep] {
        InputPlanner.steps(for: .drag(from: .element(ElementID(1)), to: .element(ElementID(2))), aim: Aim(point: start, end: end))
    }

    func testPostsAndPausesInOrder() async throws {
        let log = CallLog(), poster = RecordingPoster()
        let runner = InputRunner(gate: InputGate(poster: poster)) { log.add("\($0) after \(poster.events.count)") }
        try await runner.run([.post(.text("a")), .pause(.milliseconds(4)), .post(.text("b"))])
        XCTAssertEqual(poster.events, [.text("a"), .text("b")])
        XCTAssertEqual(log.all, ["0.004 seconds after 1"])
    }

    func testStoppingInTheMiddleOfADragLetsGoAndPostsNothingMore() async throws {
        let poster = RecordingPoster(), gate = InputGate(poster: poster)
        let runner = InputRunner(gate: gate) { _ in
            if poster.events.count == 4 { try gate.stop(.escape) }
        }
        await assertThrows(HandsStopped(reason: .escape)) { try await runner.run(self.drag()) }
        XCTAssertEqual(poster.events.suffix(2), [.drag(.left, to: start), .buttonUp(.left, at: start)])
        XCTAssertEqual(poster.events.filter { $0 == .buttonUp(.left, at: start) }.count, 1)
    }

    func testAPlanThatBreaksOffLetsGoWhileTheGateStaysOpen() async throws {
        let poster = RecordingPoster(refusing: { $0 == .drag(.left, to: self.end) })
        let gate = InputGate(poster: poster)
        await assertThrows(RecordingPoster.Refused()) {
            try await InputRunner(gate: gate) { _ in }.run(self.drag())
        }
        XCTAssertEqual(poster.events.suffix(2), [.drag(.left, to: start), .buttonUp(.left, at: start)])
        XCTAssertNil(gate.stopReason)
    }

    func testCancellingLetsGoOfAKey() async throws {
        let poster = RecordingPoster(), chord = KeyChord(.named(.down))
        let runner = InputRunner(gate: InputGate(poster: poster))
        let task = Task { try await runner.run([.post(.keyDown(chord)), .pause(.seconds(60)), .post(.keyUp(chord))]) }
        while poster.events.isEmpty { await Task.yield() }
        task.cancel()
        do {
            try await task.value
            XCTFail("was not cancelled")
        } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(poster.events, [.keyDown(chord), .keyUp(chord)])
    }

    private func assertThrows<Failure: Error & Equatable>(
        _ expected: Failure, line: UInt = #line, _ work: () async throws -> Void
    ) async {
        do {
            try await work()
            XCTFail("nothing was thrown", line: line)
        } catch { XCTAssertEqual(error as? Failure, expected, line: line) }
    }
}
