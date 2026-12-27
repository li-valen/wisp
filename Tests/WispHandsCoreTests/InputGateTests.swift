import CoreGraphics
import XCTest
@testable import WispHandsCore

final class InputGateTests: XCTestCase {
    private let start = CGPoint(x: 10, y: 20)
    private let copy = KeyChord(.character("c"), .command)

    func testPassesEventsOnWhileOpen() throws {
        let poster = RecordingPoster()
        let gate = InputGate(poster: poster)
        let events: [InputEvent] = [.move(to: start), .text("Milk"), .keyDown(copy), .keyUp(copy)]
        for event in events { try gate.post(event) }
        XCTAssertEqual(poster.events, events)
        XCTAssertNil(gate.stopReason)
        XCTAssertNoThrow(try gate.check())
    }

    func testStoppingADragTakesItBackToWhereItBegan() throws {
        let poster = RecordingPoster()
        let gate = InputGate(poster: poster)
        try gate.post(.buttonDown(.left, at: start))
        try gate.post(.drag(.left, to: CGPoint(x: 300, y: 300)))
        try gate.stop(.escape)
        XCTAssertEqual(poster.events.suffix(2), [.drag(.left, to: start), .buttonUp(.left, at: start)])
    }

    func testStoppingLetsGoOfKeysLastOneFirst() throws {
        let poster = RecordingPoster()
        let gate = InputGate(poster: poster)
        let down = KeyChord(.named(.down))
        try gate.post(.keyDown(copy))
        try gate.post(.keyDown(down))
        try gate.stop(.mouse)
        XCTAssertEqual(poster.events.suffix(2), [.keyUp(down), .keyUp(copy)])
    }

    /// A key that comes up somewhere else stays down in the app that got it.
    func testLetsGoWhereItWasPressed() async throws {
        let poster = RecordingPoster(), app = EventTarget.process(ProcessTarget(pid: 7))
        let gate = InputGate(poster: poster)
        try gate.post(.keyDown(copy), to: app)
        try gate.post(.buttonDown(.left, at: start), to: app)
        try gate.stop(.escape)
        XCTAssertEqual(poster.targets, Array(repeating: app, count: 5))

        let broken = RecordingPoster(), open = InputGate(poster: broken)
        do {
            try await InputRunner(gate: open) { _ in throw CancellationError() }.run([.post(.keyDown(copy)), .pause(.zero), .post(.keyUp(copy))], to: app)
            XCTFail("was not cancelled")
        } catch { XCTAssertTrue(error is CancellationError) }
        XCTAssertEqual(broken.events, [.keyDown(copy), .keyUp(copy)])
        XCTAssertEqual(broken.targets, [app, app])
    }

    func testReleasesOnlyWhatIsStillDown() throws {
        let poster = RecordingPoster()
        let gate = InputGate(poster: poster)
        let click: [InputEvent] = [
            .buttonDown(.right, at: start), .buttonUp(.right, at: start), .keyDown(copy), .keyUp(copy),
        ]
        for event in click { try gate.post(event) }
        try gate.stop(.app)
        XCTAssertEqual(poster.events, click)
    }

    func testStaysShutAndKeepsTheFirstReason() throws {
        let poster = RecordingPoster()
        let gate = InputGate(poster: poster)
        try gate.stop(.talkShortcut)
        try gate.stop(.mouse)
        XCTAssertEqual(gate.stopReason, .talkShortcut)
        XCTAssertThrowsError(try gate.check()) { XCTAssertEqual($0 as? HandsStopped, HandsStopped(reason: .talkShortcut)) }
        XCTAssertThrowsError(try gate.post(.text("late")))
        XCTAssertEqual(poster.events, [])
    }

    func testAFailedReleaseIsReportedAndTheOthersStillHappen() throws {
        let poster = RecordingPoster(refusing: { if case .drag = $0 { return true } else { return false } })
        let gate = InputGate(poster: poster)
        try gate.post(.keyDown(copy))
        try gate.post(.buttonDown(.left, at: start))
        XCTAssertThrowsError(try gate.stop(.escape)) { XCTAssertTrue($0 is RecordingPoster.Refused) }
        XCTAssertEqual(poster.events.suffix(2), [.buttonUp(.left, at: start), .keyUp(copy)])
        XCTAssertEqual(gate.stopReason, .escape)
    }

    func testNothingIsPostedOnceStopHasReturned() throws {
        let poster = RecordingPoster()
        let gate = InputGate(poster: poster)
        let group = DispatchGroup()
        for _ in 0..<4 {
            DispatchQueue.global().async(group: group) {
                while (try? gate.post(.text("a"))) != nil {}
            }
        }
        while poster.events.count < 50 { usleep(100) }
        try gate.stop(.escape)
        let count = poster.events.count
        XCTAssertEqual(group.wait(timeout: .now() + 5), .success)
        XCTAssertEqual(poster.events.count, count)
    }
}
