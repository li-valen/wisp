import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Holding back what the person types. No test makes a tap: events are made up and given to it, and the clock is moved by hand.
final class KeyHoldTests: XCTestCase {
    private let bench = HoldBench()
    private let pages: pid_t = 7

    private func key(_ code: CGKeyCode, isDown: Bool = true, tag: Int64 = 0) throws -> CGEvent {
        let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: isDown))
        event.setIntegerValueField(.eventSourceUserData, value: tag)
        return event
    }

    private func click(_ type: CGEventType) throws -> CGEvent {
        try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: .zero, mouseButton: .left))
    }

    // MARK: - What it keeps

    func testKeysAndClicksAreHandedOnInOrder() throws {
        try handsOn(isPointerTheirs: true, ["down 4 to 7", "press", "up 4 to 7", "down 34 to 7", "release"])
    }

    /// It was made at a place where Wisp had put the pointer.
    func testAClickIsNotOnceWispHasMovedThePointer() throws {
        try handsOn(isPointerTheirs: false, ["down 4 to 7", "up 4 to 7", "down 34 to 7"])
    }

    private func handsOn(isPointerTheirs: Bool, _ expected: [String]) throws {
        let hold = try XCTUnwrap(KeyHold.begin(for: pages, bench.mac, isPointerTheirs: { isPointerTheirs }))
        XCTAssertFalse(hold.hasCaught)
        XCTAssertTrue(bench.feeds(.keyDown, try key(4)))
        XCTAssertTrue(hold.hasCaught)
        XCTAssertTrue(bench.feeds(.leftMouseDown, try click(.leftMouseDown)))
        XCTAssertTrue(bench.feeds(.keyUp, try key(4, isDown: false)))
        XCTAssertTrue(bench.feeds(.keyDown, try key(34)))
        XCTAssertTrue(bench.feeds(.leftMouseUp, try click(.leftMouseUp)))
        XCTAssertEqual(bench.delivered, [], "not before it is over")
        hold.finish()
        XCTAssertEqual(bench.delivered, expected)
        XCTAssertEqual([bench.opened, bench.closed], [1, 1])
    }

    func testWispsOwnEventsAndWhatWasDownBeforePassThrough() throws {
        let hold = try XCTUnwrap(KeyHold.begin(for: pages, bench.mac))
        XCTAssertFalse(bench.feeds(.keyDown, try key(4, tag: HandsEventTag.value)))
        XCTAssertFalse(bench.feeds(.keyUp, try key(9, isDown: false)), "it went down before, in their own app")
        XCTAssertFalse(bench.feeds(.leftMouseUp, try click(.leftMouseUp)))
        XCTAssertFalse(hold.hasCaught)
        hold.finish()
        XCTAssertEqual(bench.delivered, [])
    }

    func testNothingIsKeptOnceItIsOver() throws {
        let hold = try XCTUnwrap(KeyHold.begin(for: pages, bench.mac))
        hold.finish()
        hold.finish()
        XCTAssertFalse(bench.feeds(.keyDown, try key(4)))
        XCTAssertEqual(bench.closed, 1)
        XCTAssertEqual(bench.delivered, [])
    }

    // MARK: - It always ends

    /// The code around it hangs, or has forgotten it: nobody calls `end`, and nobody holds on to it any more.
    func testItLetsGoByItselfAfterItsLimit() throws {
        let ended = CallNotes()
        XCTAssertNotNil(KeyHold.begin(for: pages, bench.mac, onLimit: { ended.all.append("limit") }))
        XCTAssertTrue(bench.feeds(.keyDown, try key(4)))
        bench.advance(by: .milliseconds(1_499))
        XCTAssertTrue(bench.feeds(.keyDown, try key(5)))
        XCTAssertEqual([bench.closed, ended.all.count], [0, 0])
        bench.advance(by: .milliseconds(1))
        XCTAssertEqual([bench.closed, ended.all.count], [1, 1])
        XCTAssertEqual(bench.delivered, ["down 4 to 7", "down 5 to 7"])
        XCTAssertFalse(bench.feeds(.keyDown, try key(6)))
    }

    /// Their keys may be for another window of the very app that Wisp has borrowed, and that one has to have them again first.
    func testAtTheLimitTheirWindowComesBackBeforeTheirKeys() throws {
        let bench = bench
        XCTAssertNotNil(KeyHold.begin(for: pages, bench.mac, onLimit: { bench.note("window") }))
        XCTAssertTrue(bench.feeds(.keyDown, try key(4)))
        bench.advance(by: KeyHold.limit)
        XCTAssertEqual(bench.order.suffix(3), ["let go", "window", "down 4 to 7"], "and nothing is held any more while that takes a moment")
    }

    /// The alarm runs on a queue, and that may be late. A key that comes after the limit is never held all the same.
    func testAKeyAfterTheLimitPassesAlsoWhenTheAlarmIsLate() throws {
        let hold = try XCTUnwrap(KeyHold.begin(for: pages, bench.mac))
        XCTAssertTrue(bench.feeds(.keyDown, try key(4)))
        bench.advance(by: .seconds(2), alarms: false)
        XCTAssertFalse(bench.feeds(.keyDown, try key(5)))
        XCTAssertTrue(hold.isOver)
        XCTAssertEqual(bench.delivered, ["down 4 to 7"])
        bench.advance(by: .zero)
        XCTAssertEqual([bench.closed, bench.delivered.count], [1, 1], "and only once")
    }

    func testTheLimitDoesNothingMoreAfterAnOrdinaryEnd() throws {
        let ended = CallNotes()
        let hold = try XCTUnwrap(KeyHold.begin(for: pages, bench.mac, onLimit: { ended.all.append("limit") }))
        hold.finish()
        bench.advance(by: .seconds(5))
        XCTAssertEqual([bench.closed, ended.all.count], [1, 0])
    }

    /// The alarm is set before the tap is made, so that not even a failure right after that can leave one behind.
    func testTheAlarmComesBeforeTheTap() throws {
        _ = KeyHold.begin(for: pages, bench.mac)
        XCTAssertEqual(bench.order, ["alarm", "tap"])
    }

    /// macOS switches off a tap that is too slow. Then the next key goes to the app in front, so it is over.
    func testATapThatMacOSTurnsOffIsOver() throws {
        for type in [CGEventType.tapDisabledByTimeout, .tapDisabledByUserInput] {
            let bench = HoldBench()
            let hold = try XCTUnwrap(KeyHold.begin(for: pages, bench.mac))
            XCTAssertTrue(bench.feeds(.keyDown, try key(4)))
            XCTAssertFalse(bench.feeds(type, try key(0)))
            XCTAssertTrue(hold.isOver)
            XCTAssertEqual(bench.delivered, ["down 4 to 7"])
        }
    }

    // MARK: - When it does not begin

    func testItNeverBeginsWhileTypingIsProtected() {
        bench.isProtected = true
        XCTAssertNil(KeyHold.begin(for: pages, bench.mac))
        XCTAssertEqual(bench.order, [])
    }

    func testWithoutATapThereIsNoHold() {
        bench.allowsTap = false
        XCTAssertNil(KeyHold.begin(for: pages, bench.mac, onLimit: { XCTFail("nothing was held") }))
        bench.advance(by: .seconds(2))
    }

    /// The one that the app has, on a queue and with the real clock. Its tap keeps nothing here.
    func testTheRealAlarmGoesOff() async throws {
        let (bench, done) = (HoldBench(), expectation(description: "the limit"))
        let mac = KeyHold.Mac(
            tap: bench.mac.tap, isProtected: { false }, deliver: bench.mac.deliver, click: bench.mac.click, now: { .now }, after: KeyHold.Mac.alarm
        )
        let start = ContinuousClock.now
        XCTAssertNotNil(KeyHold.begin(for: pages, mac, onLimit: { done.fulfill() }))
        await fulfillment(of: [done], timeout: 10)
        XCTAssertGreaterThanOrEqual(start.duration(to: .now), KeyHold.limit)
        XCTAssertEqual(bench.closed, 1)
    }
}

/// What a hold needs of macOS, made up. Its clock only moves by hand.
final class HoldBench: @unchecked Sendable {
    private var time = ContinuousClock.now
    private var alarms: [(at: ContinuousClock.Instant, ring: @Sendable () -> Void)] = []
    private var keeps: KeyHold.Keeps?
    private(set) var order: [String] = [], delivered: [String] = []
    private(set) var opened = 0, closed = 0
    var isProtected = false, allowsTap = true

    var mac: KeyHold.Mac {
        KeyHold.Mac(tap: { [self] keeps in
            guard allowsTap else { return nil }
            order.append("tap")
            opened += 1
            self.keeps = keeps
            return { [self] in
                closed += 1
                order.append("let go")
            }
        }, isProtected: { [self] in isProtected }, deliver: { [self] event, app in
            let words = "\(event.type == .keyDown ? "down" : "up") \(event.getIntegerValueField(.keyboardEventKeycode)) to \(app)"
            delivered.append(words)
            order.append(words)
        }, click: { [self] event in
            let words = event.type == .leftMouseDown ? "press" : "release"
            delivered.append(words)
            order.append(words)
        }, now: { [self] in time }, after: { [self] wait, ring in
            order.append("alarm")
            alarms.append((time + wait, ring))
        })
    }

    func note(_ words: String) { order.append(words) }
    func forget() { order = [] }

    /// Whether the event was held back.
    func feeds(_ type: CGEventType, _ event: CGEvent) -> Bool { keeps?(type, event) ?? false }

    func advance(by duration: Duration, alarms isOnTime: Bool = true) {
        time += duration
        guard isOnTime else { return }
        let due = alarms.filter { $0.at <= time }
        alarms.removeAll { $0.at <= time }
        due.forEach { $0.ring() }
    }
}
