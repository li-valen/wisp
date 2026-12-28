import XCTest
@testable import WispHandsCore

final class StopRuleTests: XCTestCase {
    /// Which of these presses stops, counted from 0.
    private func stops(_ times: [Double]) -> Int? {
        var rule = StopRule()
        for (index, time) in times.enumerated() {
            let (next, isStop) = rule.pressingEscape(at: time)
            if isStop { return index }
            rule = next
        }
        return nil
    }

    func testEscTwiceWithinASecondStops() {
        XCTAssertNil(stops([5]))
        XCTAssertEqual(stops([5, 6]), 1)
        XCTAssertNil(stops([5, 6.01]))
        XCTAssertEqual(stops([5, 6.5, 7]), 2, "the last two count")
    }
}
