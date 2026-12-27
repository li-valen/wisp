import CoreMedia
@testable import LiveWatch
import XCTest

final class HostTimeTests: XCTestCase {
    func testAFrameFromATenthOfASecondAgo() {
        let now = ContinuousClock.now
        let ticks = CMClockConvertHostTimeToSystemUnits(CMTime(value: 100, timescale: 1000))
        let instant = HostTime.instant(ofTicks: 5_000_000_000 - ticks, nowTicks: 5_000_000_000, now: now)
        let age = instant.duration(to: now)
        XCTAssertGreaterThan(age, .milliseconds(99.9))
        XCTAssertLessThan(age, .milliseconds(100.1))
    }

    func testAFrameIsNeverFromTheFuture() {
        let now = ContinuousClock.now
        XCTAssertEqual(HostTime.instant(ofTicks: 2_000, nowTicks: 1_000, now: now), now)
    }

    func testTheSystemsClockIsReadTheSameWay() {
        let before = ContinuousClock.now
        let instant = HostTime.instant(ofTicks: mach_absolute_time())
        XCTAssertGreaterThan(instant, before - .milliseconds(50))
        XCTAssertLessThanOrEqual(instant, .now)
    }
}
