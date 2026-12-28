import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// A press through accessibility, which an app may take a quarter of a second to answer.
final class PressTests: XCTestCase {
    /// Under the lock of the gate it would hold up Esc for as long.
    func testAStopDuringAPressThatHangsReturnsAtOnce() throws {
        let gate = InputGate(poster: HandsTestPoster()), node = HandsTestNode("AXButton")
        let (pressing, goesOn, done) = (DispatchSemaphore(value: 0), DispatchSemaphore(value: 0), DispatchSemaphore(value: 0))
        node.onPress = {
            pressing.signal()
            goesOn.wait()
        }
        DispatchQueue.global().async {
            do { _ = try node.isPressed(through: gate) } catch { XCTFail("\(error)") }
            done.signal()
        }
        pressing.wait()
        let begin = ContinuousClock.now
        let stop = Task.detached { try gate.stop(.escape) }
        let isStopped = expectation(description: "stopped")
        Task {
            _ = await stop.result
            isStopped.fulfill()
        }
        wait(for: [isStopped], timeout: 5)
        XCTAssertLessThan(begin.duration(to: .now), .milliseconds(500))
        goesOn.signal()
        done.wait()
        XCTAssertThrowsError(try node.isPressed(through: gate), "and nothing is pressed any more")
        XCTAssertEqual(gate.toScreen.presses, 1)
    }
}
