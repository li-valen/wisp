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

    private func moves(_ points: [(x: Double, at: Double)]) -> [SeenInput] {
        points.map { SeenInput(.moved(to: CGPoint(x: $0.x, y: 50)), at: $0.at) }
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
        XCTAssertEqual(reason(moves([(0, 0), (10, 0.05), (20, 0.1)])), .mouse)
        XCTAssertNil(reason(moves([(0, 0), (40, 0.1)])), "two moves")
        XCTAssertNil(reason(moves([(0, 0), (1, 0.05), (2, 0.1), (1, 0.15), (0, 0.2)])), "a nudge of the desk")
        XCTAssertNil(reason(moves([(0, 0), (10, 0.2), (20, 0.4), (30, 0.6)])), "too slow")
        XCTAssertEqual(reason(moves([(0, 0), (22, 0.05), (0, 0.1)])), .mouse, "back and forth")
    }

    func testAMoveBetweenTwoEscDoesNotHideThem() {
        let inputs = [SeenInput(.escape, at: 0)] + moves([(0, 0.1)]) + [SeenInput(.escape, at: 0.5)]
        XCTAssertEqual(reason(inputs), .escape)
    }

    func testWispsOwnMoveIsNotTakenForTheUsers() {
        var rule = StopRule()
        for input in moves([(0, 0), (1, 0.02)]) { rule = rule.seeing(input).0 }
        rule = rule.afterOwnMove()
        for input in moves([(800, 0.04), (801, 0.06), (802, 0.08)]) {
            let (next, reason) = rule.seeing(input)
            XCTAssertNil(reason)
            rule = next
        }
    }
}
