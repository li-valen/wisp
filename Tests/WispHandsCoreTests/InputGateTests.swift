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

    func testAKeyThatWasHeldComesUpOnce() throws {
        let poster = RecordingPoster(), gate = InputGate(poster: poster)
        try gate.post(.keyDown(copy))
        try gate.lifts(copy)
        try gate.stop(.escape)
        try gate.lifts(copy)
        XCTAssertEqual(poster.events, [.keyDown(copy), .keyUp(copy)])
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
        try gate.stop(.app)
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
        try gate.stop(.escape)
        try gate.stop(.app)
        XCTAssertEqual(gate.stopReason, .escape)
        XCTAssertThrowsError(try gate.check()) { XCTAssertEqual($0 as? HandsStopped, HandsStopped(reason: .escape)) }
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

    // MARK: - A borrowed front

    func testNothingGoesToTheScreenOnceTheFrontIsGivenBackButKeysStillComeUp() async throws {
        let poster = RecordingPoster(), gate = InputGate(poster: poster), isLent = Flag()
        isLent.value = true
        gate.lend { isLent.value }
        do {
            try await InputRunner(gate: gate) { _ in isLent.value = false }.run([.post(.keyDown(copy)), .pause(.zero), .post(.text("late"))])
            XCTFail("it went on")
        } catch { XCTAssertEqual(error as? HandsFailure, .interrupted) }
        XCTAssertEqual(poster.events, [.keyDown(copy), .keyUp(copy)])
        XCTAssertThrowsError(try gate.post(.text("late")))
        XCTAssertNoThrow(try gate.post(.text("there"), to: .process(ProcessTarget(pid: 7))), "that is another way")
        gate.lend(while: nil)
        XCTAssertNoThrow(try gate.post(.text("again")))
    }

    func testItKnowsWhatWentToTheScreenAndWhereThePointerIs() throws {
        let gate = InputGate(poster: RecordingPoster()), end = CGPoint(x: 90, y: 20)
        XCTAssertNil(gate.toScreen.last)
        try gate.post(.move(to: start))
        try gate.post(.text("Milk"))
        XCTAssertEqual([gate.toScreen.pointer, start], [start, start])
        try gate.post(.drag(.left, to: end))
        try gate.post(.scroll(down: 100, right: 0, at: start), to: .process(ProcessTarget(pid: 7)))
        XCTAssertEqual(gate.toScreen.pointer, end)
        XCTAssertEqual(gate.toScreen.count, 3)
        XCTAssertLessThan(try XCTUnwrap(gate.toScreen.last).duration(to: .now), .seconds(5))
    }

    /// A press through accessibility is no event. In an app that is not in front any more it may answer "ok" and do nothing.
    func testNothingIsPressedOnceTheFrontIsGivenBack() throws {
        let gate = InputGate(poster: RecordingPoster())
        gate.lend { false }
        XCTAssertThrowsError(try gate.check()) { XCTAssertEqual($0 as? HandsFailure, .interrupted) }
        gate.lend(while: nil)
        XCTAssertNoThrow(try gate.check())
        gate.lend { false }
        try gate.stop(.escape)
        XCTAssertThrowsError(try gate.check()) { XCTAssertEqual($0 as? HandsStopped, HandsStopped(reason: .escape), "a stop comes first") }
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var isOn = false
    var value: Bool {
        get { lock.withLock { isOn } }
        set { lock.withLock { isOn = newValue } }
    }
}
