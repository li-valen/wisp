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

    /// When, and never which key: only those that can change apps are told apart.
    func testItNotesWhenThePersonDidSomething() throws {
        func times(_ type: CGEventType, _ event: CGEvent) -> (input: Bool, scroll: Bool, change: Bool) {
            let person = PersonWatch(counted: { _ in .seconds(1_000) }, isProtected: { false }, isHolding: { false })
            StopWatcher(isAllowed: { false }, person: person).handle(type, event, at: 0)
            let isNow = { (time: Duration) in time < .seconds(100) }
            return (isNow(person.person.sinceInput()), isNow(person.person.sinceScroll()), isNow(person.person.sinceSwitch()))
        }
        XCTAssertTrue(times(.keyDown, try key(0)) == (true, false, false))
        XCTAssertTrue(times(.keyDown, try key(36)) == (true, false, true), "Return opens things")
        let shortcut = try key(48)
        shortcut.flags = .maskCommand
        XCTAssertTrue(times(.keyDown, shortcut) == (true, false, true))
        XCTAssertTrue(times(.flagsChanged, try key(55)) == (false, false, true), "cmd+tab ends when Command comes up")
        XCTAssertTrue(times(.flagsChanged, try key(56)) == (false, false, false), "Shift alone types nothing")
        XCTAssertTrue(times(.leftMouseDown, try mouse(.leftMouseDown)) == (true, false, true))
        XCTAssertTrue(times(.scrollWheel, try scroll(by: 3)) == (false, true, false))
        XCTAssertTrue(times(.leftMouseDown, tagged(try mouse(.leftMouseDown))) == (false, false, false), "Wisp's own")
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

    func testMovingTheMouseDoesNotStopIt() throws {
        let watcher = watcher()
        for step in 0..<50 { watcher.handle(.mouseMoved, try mouse(.mouseMoved, x: Double(step) * 40, way: 40), at: Double(step) / 100) }
        XCTAssertEqual(reasons, [])
        watcher.handle(.leftMouseDown, try mouse(.leftMouseDown), at: 1)
        XCTAssertEqual(reasons, [.mouse])
    }

    func testAJumpOfThePointerByWispIsNotTheUsersMove() throws {
        let watcher = watcher()
        watcher.handle(.leftMouseDown, tagged(try mouse(.leftMouseDown)), at: 0)
        watcher.handle(.leftMouseDragged, tagged(try mouse(.leftMouseDragged, x: 900, way: 899)), at: 0.03)
        for (x, time) in [(901, 0.04), (902, 0.06), (903, 0.08)] as [(Double, Double)] {
            watcher.handle(.leftMouseDragged, try mouse(.leftMouseDragged, x: x, way: 1), at: time)
        }
        XCTAssertEqual(reasons, [])
    }

    /// Wisp posts an event every 12 ms while it drags, and a mouse reports about as often. macOS may call the user's move either name.
    func testTheMouseStopsADragWhileItRunsAndNotOnceItIsOver() throws {
        for type in [CGEventType.mouseMoved, .leftMouseDragged] {
            reasons = []
            let watcher = watcher()
            let moveAbout = { (start: Double) in
                for step in 0..<10 {
                    watcher.handle(.leftMouseDragged, self.tagged(try self.mouse(.leftMouseDragged, x: 700, way: 40)), at: start + Double(step) * 0.012)
                    watcher.handle(type, try self.mouse(type, x: 700, way: 10), at: start + Double(step) * 0.012 + 0.004)
                }
            }
            watcher.handle(.leftMouseDown, tagged(try mouse(.leftMouseDown)), at: 0)
            watcher.handle(.leftMouseUp, tagged(try mouse(.leftMouseUp)), at: 0.01)
            try moveAbout(0.02)
            XCTAssertEqual(reasons, [], "only a click so far")
            watcher.handle(.leftMouseDown, tagged(try mouse(.leftMouseDown)), at: 1)
            try moveAbout(1)
            XCTAssertEqual(reasons.first, .mouse, "\(type.rawValue)")
        }
    }
}
