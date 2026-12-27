import os
import WispHandsCore
import XCTest
@testable import WispHands

/// Made-up events. Nothing here listens to the Mac.
private final class FakeEvents: ScreenEvents {
    private struct State {
        var last: ContinuousClock.Instant?
        var isOn = false
        var windowAfter = 0
        var asked = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    init(windowAfter: Int = 0) { state.withLock { $0.windowAfter = windowAfter } }

    var last: ContinuousClock.Instant? { state.withLock { $0.last } }
    var isOn: Bool { state.withLock { $0.isOn } }
    var asked: Int { state.withLock { $0.asked } }

    func start() { state.withLock { $0.isOn = true } }
    func stop() { state.withLock { $0.isOn = false } }
    func canHear() -> Bool { true }
    func note() { state.withLock { $0.last = .now } }

    func hasWindow() -> Bool {
        state.withLock {
            $0.asked += 1
            return $0.asked > $0.windowAfter
        }
    }
}

final class ScreenSettlerTests: XCTestCase {
    private let click = SettleMoment.after(.click(.element(ElementID(1))))

    func testWaitsForQuietAfterTheLastEvent() async throws {
        let events = FakeEvents()
        let settler = ScreenSettler(events: events)
        await settler.begin()
        XCTAssertTrue(events.isOn)
        let start = ContinuousClock.now
        let noise = Task {
            for _ in 0..<4 {
                try await Task.sleep(for: .milliseconds(20))
                events.note()
            }
        }
        try await settler.settle(.endOfTurn)
        try await noise.value
        let last = try XCTUnwrap(events.last)
        XCTAssertGreaterThanOrEqual(last - start, .milliseconds(80), "every event came before it settled")
        XCTAssertGreaterThanOrEqual(ContinuousClock.now - last, .milliseconds(119))
        await settler.end()
        XCTAssertFalse(events.isOn)
    }

    func testTheEndOfATurnCountsFromTheLastStep() async throws {
        let settler = ScreenSettler(events: FakeEvents())
        await settler.begin()
        try await settler.settle(click)
        try await Task.sleep(for: .milliseconds(130))
        let start = ContinuousClock.now
        try await settler.settle(.endOfTurn)
        XCTAssertLessThan(ContinuousClock.now - start, .milliseconds(100), "it was quiet long enough already")
    }

    func testWaitsForTheWindowOfAnAppThatStarts() async throws {
        let events = FakeEvents(windowAfter: 2)
        let settler = ScreenSettler(events: events)
        await settler.begin()
        try await settler.settle(.after(.open("Notes")))
        XCTAssertEqual(events.asked, 3)
    }

    func testCancellingEndsTheWait() async {
        let settler = ScreenSettler(events: FakeEvents(windowAfter: .max))
        let task = Task { try await settler.settle(.after(.open("Notes"))) }
        task.cancel()
        do {
            try await task.value
            XCTFail("a cancelled wait has to throw")
        } catch { XCTAssertTrue(error is CancellationError) }
    }
}
