import CoreGraphics
import XCTest
@testable import WispHandsCore

final class StopRuleTests: XCTestCase {
    private func reason(_ inputs: [SeenInput]) -> StopReason? {
        var rule = StopRule()
        for input in inputs {
            let (next, reason) = rule.seeing(input)
            if let reason { return reason }
            rule = next
        }
        return nil
    }

    private func moves(_ ways: [(x: Double, at: Double)]) -> [SeenInput] {
        ways.map { SeenInput(.moved(by: CGVector(dx: $0.x, dy: 0)), at: $0.at) }
    }

    func testEscTwiceWithinASecondStops() {
        XCTAssertNil(reason([SeenInput(.escape, at: 5)]))
        XCTAssertEqual(reason([SeenInput(.escape, at: 5), SeenInput(.escape, at: 6)]), .escape)
        XCTAssertNil(reason([SeenInput(.escape, at: 5), SeenInput(.escape, at: 6.01)]))
        XCTAssertEqual(reason([5, 6.5, 7].map { SeenInput(.escape, at: $0) }), .escape, "the last two count")
    }

    func testAClickAndAScrollStopAtOnce() {
        XCTAssertEqual(reason([SeenInput(.button, at: 0)]), .mouse)
        XCTAssertEqual(reason([SeenInput(.scrolled, at: 0)]), .mouse)
    }

    func testTheMouseHasToReallyMove() {
        XCTAssertEqual(reason(moves([(4, 0), (8, 0.05), (8, 0.1)])), .mouse)
        XCTAssertNil(reason(moves([(20, 0), (40, 0.1)])), "two moves")
        XCTAssertNil(reason(moves([(1, 0), (1, 0.05), (1, 0.1), (-1, 0.15), (-1, 0.2)])), "a nudge of the desk")
        XCTAssertNil(reason(moves([(8, 0), (8, 0.2), (8, 0.4), (8, 0.6)])), "too slow")
        XCTAssertEqual(reason(moves([(2, 0), (22, 0.05), (-22, 0.1)])), .mouse, "back and forth")
    }

    func testAMoveBetweenTwoEscDoesNotHideThem() {
        let inputs = [SeenInput(.escape, at: 0)] + moves([(0, 0.1)]) + [SeenInput(.escape, at: 0.5)]
        XCTAssertEqual(reason(inputs), .escape)
    }
}
