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

    private func mouse(_ type: CGEventType) throws -> CGEvent {
        try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: .zero, mouseButton: .left))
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

    /// They go on with their own work.
    func testNothingThatTheMouseDoesStopsIt() throws {
        let watcher = watcher()
        for time in [0, 0.1, 0.2] {
            watcher.handle(.leftMouseDown, try mouse(.leftMouseDown), at: time)
            watcher.handle(.scrollWheel, try scroll(by: 30), at: time)
        }
        XCTAssertEqual(reasons, [])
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
        for (code, flags) in [(124, CGEventFlags.maskControl), (48, .maskAlternate), (99, []), (160, [])] as [(UInt16, CGEventFlags)] {
            let press = try key(code)
            press.flags = flags
            XCTAssertTrue(times(.keyDown, press) == (true, false, true), "another desktop, a switch of their own, F3, Mission Control: \(code)")
        }
        XCTAssertTrue(times(.keyDown, try key(36)) == (true, false, true), "Return opens things")
        let shortcut = try key(48)
        shortcut.flags = .maskCommand
        XCTAssertTrue(times(.keyDown, shortcut) == (true, false, true))
        XCTAssertTrue(times(.flagsChanged, try key(55)) == (false, false, true), "cmd+tab ends when Command comes up")
        XCTAssertTrue(times(.flagsChanged, try key(58)) == (false, false, true), "and so may Option")
        XCTAssertTrue(times(.flagsChanged, try key(56)) == (false, false, false), "Shift alone types nothing")
        XCTAssertTrue(times(.leftMouseDown, try mouse(.leftMouseDown)) == (true, false, true))
        XCTAssertTrue(times(.scrollWheel, try scroll(by: 3)) == (false, true, false))
        XCTAssertTrue(times(.leftMouseDown, tagged(try mouse(.leftMouseDown))) == (false, false, false), "Wisp's own")
    }

    func testTheGlideAfterAScrollAndRestingFingersAreNoScroll() throws {
        let person = PersonWatch(counted: { _ in .seconds(1_000) }, isProtected: { false }, isHolding: { false })
        let watcher = StopWatcher(isAllowed: { false }, person: person)
        let glide = try scroll(by: 30)
        glide.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 2)
        watcher.handle(.scrollWheel, glide, at: 0)
        watcher.handle(.scrollWheel, try scroll(by: 0), at: 1)
        XCTAssertGreaterThan(person.person.sinceScroll(), .seconds(100))
    }

    func testWispsOwnEventsNeverStopIt() throws {
        let watcher = watcher()
        for time in [0, 0.1] { watcher.handle(.keyDown, tagged(try key(53)), at: time) }
        watcher.handle(.leftMouseDown, tagged(try mouse(.leftMouseDown)), at: 0.2)
        watcher.handle(.scrollWheel, tagged(try scroll(by: 100)), at: 0.3)
        XCTAssertEqual(reasons, [])
    }
}
