import WispHandsCore
import XCTest
@testable import WispHands

/// Feeds made-up events in directly. No event tap is made and nothing is posted.
@MainActor
final class StopWatcherTests: XCTestCase {
    private var reasons: [StopReason] = []

    private func watcher() -> StopWatcher {
        let watcher = StopWatcher { false }
        watcher.listen { self.reasons.append($0) }
        return watcher
    }

    private func key(_ code: UInt16, isRepeat: Bool = false) throws -> CGEvent {
        let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: true))
        event.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
        return event
    }

    /// `way` is what the mouse itself says about how far it moved.
    private func mouse(_ type: CGEventType, x: Double = 0, way: Int64 = 0) throws -> CGEvent {
        let event = try XCTUnwrap(CGEvent(
            mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: x, y: 0), mouseButton: .left
        ))
        event.setIntegerValueField(.mouseEventDeltaX, value: way)
        event.setIntegerValueField(.mouseEventDeltaY, value: 0)
        return event
    }

    private func scroll(by points: Int32) throws -> CGEvent {
        try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: points, wheel2: 0, wheel3: 0))
    }

    private func tagged(_ event: CGEvent) -> CGEvent {
        event.setIntegerValueField(.eventSourceUserData, value: HandsEventTag.value)
        return event
    }

    func testWithoutPermissionItThrowsBeforeMacOSCouldAsk() {
        XCTAssertThrowsError(try StopWatcher { false }.start { _ in }) { XCTAssertEqual($0 as? AccessError, .notAllowed) }
    }

    func testEscTwiceStopsAndOtherKeysDoNot() throws {
        let watcher = watcher()
        for (code, time) in [(0, 0), (0, 0.1), (53, 0.2)] as [(UInt16, Double)] {
            watcher.handle(.keyDown, try key(code), at: time)
        }
        XCTAssertEqual(reasons, [])
        watcher.handle(.keyDown, try key(53), at: 0.5)
        XCTAssertEqual(reasons, [.escape])
    }

    func testHoldingEscIsOnePress() throws {
        let watcher = watcher()
        watcher.handle(.keyDown, try key(53), at: 0)
        for time in [0.5, 0.6] { watcher.handle(.keyDown, try key(53, isRepeat: true), at: time) }
        XCTAssertEqual(reasons, [])
    }

    func testClicksAndRealScrollsStop() throws {
        let watcher = watcher()
        watcher.handle(.otherMouseDown, try mouse(.otherMouseDown), at: 0)
        watcher.handle(.scrollWheel, try scroll(by: 3), at: 1)
        XCTAssertEqual(reasons, [.mouse, .mouse])
    }

    func testTheGlideAfterAScrollAndRestingFingersDoNot() throws {
        let watcher = watcher()
        let glide = try scroll(by: 30)
        glide.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 2)
        watcher.handle(.scrollWheel, glide, at: 0)
        watcher.handle(.scrollWheel, try scroll(by: 0), at: 1)
        XCTAssertEqual(reasons, [])
    }

    func testWispsOwnEventsNeverStopIt() throws {
        let watcher = watcher()
        for time in [0, 0.1] { watcher.handle(.keyDown, tagged(try key(53)), at: time) }
        watcher.handle(.leftMouseDown, tagged(try mouse(.leftMouseDown)), at: 0.2)
        watcher.handle(.scrollWheel, tagged(try scroll(by: 100)), at: 0.3)
        XCTAssertEqual(reasons, [])
    }

    func testAJumpOfThePointerByWispIsNotTheUsersMove() throws {
        let watcher = watcher()
        for (x, time) in [(0, 0), (1, 0.02)] as [(Double, Double)] {
            watcher.handle(.mouseMoved, try mouse(.mouseMoved, x: x, way: 1), at: time)
        }
        watcher.handle(.mouseMoved, tagged(try mouse(.mouseMoved, x: 900, way: 899)), at: 0.03)
        for (x, time) in [(901, 0.04), (902, 0.06), (903, 0.08)] as [(Double, Double)] {
            watcher.handle(.mouseMoved, try mouse(.mouseMoved, x: x, way: 1), at: time)
        }
        XCTAssertEqual(reasons, [])
        for (x, time) in [(920, 0.1), (940, 0.12)] as [(Double, Double)] {
            watcher.handle(.leftMouseDragged, try mouse(.leftMouseDragged, x: x, way: 18), at: time)
        }
        XCTAssertEqual(reasons, [.mouse])
    }

    /// Wisp posts an event every 8 to 12 ms while it drags or scrolls, and a mouse reports about as often.
    func testTheMouseStopsADragAndAScrollWhileTheyRun() throws {
        let own: [(CGEventType, Int, () throws -> CGEvent)] = [
            (.leftMouseDragged, 12, { try self.mouse(.leftMouseDragged, x: 700, way: 40) }),
            (.scrollWheel, 8, { try self.scroll(by: -100) }),
        ]
        for (type, pause, event) in own {
            reasons = []
            let watcher = watcher()
            for millisecond in 0..<100 {
                let time = Double(millisecond) / 1000
                if millisecond % pause == 0 { watcher.handle(type, tagged(try event()), at: time) }
                if millisecond % 8 == 4 { watcher.handle(.mouseMoved, try mouse(.mouseMoved, x: 700, way: 10), at: time) }
            }
            XCTAssertEqual(reasons.first, .mouse, "\(type)")
        }
    }
}
