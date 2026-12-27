import LiveWatchCore
import LiveWatchFakes
import XCTest

final class VirtualClockTests: XCTestCase {
    func testTimeStandsStillUntilItIsAdvanced() async throws {
        let clock = VirtualClock()
        let log = CallLog()
        let work = Task {
            try await clock.sleep(until: clock.at(.milliseconds(50)))
            log.add("woke at \(clock.start.duration(to: clock.now))")
        }
        try await clock.waitForSleepers(1)
        await clock.advance(by: .milliseconds(49))
        XCTAssertEqual(log.all, [])
        await clock.advance(by: .milliseconds(1))
        try await work.value
        XCTAssertEqual(log.all, ["woke at 0.05 seconds"])
    }

    func testEveryoneWakesAtTheirOwnMomentAlsoWhenTheySleepAgain() async throws {
        let clock = VirtualClock()
        let log = CallLog()
        let twice = Task {
            for step in 1...2 {
                try await clock.sleep(until: clock.now + .milliseconds(20))
                log.add("a\(step) \(clock.start.duration(to: clock.now))")
            }
        }
        let once = Task {
            try await clock.sleep(until: clock.at(.milliseconds(30)))
            log.add("b \(clock.start.duration(to: clock.now))")
        }
        try await clock.waitForSleepers(2)
        await clock.advance(by: .seconds(1))
        try await twice.value
        try await once.value
        XCTAssertEqual(log.all, ["a1 0.02 seconds", "b 0.03 seconds", "a2 0.04 seconds"])
        XCTAssertEqual(clock.now, clock.at(.seconds(1)))
    }

    func testCancellingEndsTheSleep() async throws {
        let clock = VirtualClock()
        let asleep = Task { try await clock.sleep(until: clock.at(.seconds(1))) }
        try await clock.waitForSleepers(1)
        asleep.cancel()
        let early = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            try await clock.sleep(until: clock.at(.seconds(1)))
        }
        for work in [asleep, early] {
            do {
                try await work.value
                XCTFail("a cancelled sleep has to throw")
            } catch {
                XCTAssertTrue(error is CancellationError)
            }
        }
    }

    func testAPastMomentReturnsAtOnce() async throws {
        let clock = VirtualClock()
        try await clock.sleep(until: clock.start)
    }

    func testTheSystemClockThrowsWhenCancelled() async {
        let work = Task { try await SystemWatchClock().sleep(until: .now + .seconds(60)) }
        work.cancel()
        let result = await work.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
    }
}
