import os
import XCTest
@testable import LiveWatch
import LiveWatchCore

/// When a covered window is captured to keep its app awake, and when not. Nothing is captured here.
final class WindowStreamTests: XCTestCase {
    private struct State {
        var log: [String] = []
        var ends: [Int: @Sendable () -> Void] = [:]
        var isWanted = true
        var isRefused = false
    }

    private struct Capture: WindowCapture {
        let stopped: @Sendable () -> Void
        func stop() async { stopped() }
    }

    private let state = OSAllocatedUnfairLock(initialState: State())
    private var log: [String] { state.withLock { $0.log } }

    private func stream() -> WindowStream {
        WindowStream(isWanted: { [state] in state.withLock { $0.isWanted } }, start: { [state] window, end in
            try state.withLock {
                $0.log.append("start \(window)")
                $0.ends[window] = end
                if $0.isRefused { throw LiveFeedError.notAllowed }
            }
            return Capture { state.withLock { $0.log.append("stop \(window)") } }
        }, sleep: { [state] time in state.withLock { $0.log.append("wait \(time)") } })
    }

    func testItBeginsOnceForAWindowAndEndsWithTheTask() async {
        let stream = stream()
        for _ in 0..<3 {
            let isAwake = await stream.wake(7)
            XCTAssertTrue(isAwake)
        }
        XCTAssertEqual(log, ["start 7", "wait 0.15 seconds"], "only the first look has to wait")
        await stream.rest()
        await stream.rest()
        XCTAssertEqual(log.last, "stop 7")
        XCTAssertEqual(log.count, 3)
    }

    func testBothTheReaderAndTheHandsWaitForTheSameStart() async {
        let stream = stream()
        async let one = stream.wake(7)
        async let two = stream.wake(7)
        let both = await [one, two]
        XCTAssertEqual(both, [true, true])
        XCTAssertEqual(log.filter { $0 == "start 7" }.count, 1)
    }

    func testAnotherWindowGetsAStreamOfItsOwn() async {
        let stream = stream()
        _ = await stream.wake(7)
        _ = await stream.wake(8)
        XCTAssertEqual(log.filter { !$0.hasPrefix("wait") }.sorted(), ["start 7", "start 8", "stop 7"])
        await stream.rest()
        XCTAssertEqual(log.last, "stop 8")
    }

    func testWithTheSwitchOffNothingIsCaptured() async {
        let stream = stream()
        state.withLock { $0.isWanted = false }
        let isAwake = await stream.wake(7)
        XCTAssertFalse(isAwake)
        XCTAssertEqual(log, [])
        state.withLock { $0.isWanted = true }
        _ = await stream.wake(7)
        state.withLock { $0.isWanted = false }
        _ = await stream.wake(7)
        XCTAssertEqual(log.last, "stop 7", "the switch counts at once")
    }

    func testWhatMacOSRefusesOrThePersonEndsIsNotTriedAgainAndAgain() async throws {
        let stream = stream()
        state.withLock { $0.isRefused = true }
        for _ in 0..<2 {
            let isAwake = await stream.wake(7)
            XCTAssertFalse(isAwake)
        }
        XCTAssertEqual(log, ["start 7"])
        await stream.rest()
        state.withLock { $0.isRefused = false }
        _ = await stream.wake(7)
        XCTAssertEqual(log.filter { $0 == "start 7" }.count, 2, "the next time it is behind")
        state.withLock { $0.ends[7] }?()
        for _ in 0..<200 {
            if await !stream.wake(7) { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        let isAwake = await stream.wake(7)
        XCTAssertFalse(isAwake)
        XCTAssertEqual(log.filter { $0 == "start 7" }.count, 2)
    }
}
