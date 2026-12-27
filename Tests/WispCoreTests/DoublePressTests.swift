import WispCore
import XCTest

final class DoublePressTests: XCTestCase {
    private let start = ContinuousClock.now

    /// Feeds in taps, each with its start and end in milliseconds, and tells which of them completed a pair.
    private func pairs(_ taps: [ClosedRange<Int>]) -> [Bool] {
        var state = DoublePress()
        return taps.map { tap in
            let (next, isDouble) = state.tapped(
                from: start + .milliseconds(tap.lowerBound), to: start + .milliseconds(tap.upperBound)
            )
            state = next
            return isDouble
        }
    }

    func testTwoQuickTapsAreADoublePress() {
        XCTAssertEqual(pairs([0...80, 200...290]), [false, true])
        XCTAssertEqual(pairs([0...80, 480...500]), [false, true], "The longest gap still counts")
    }

    func testTwoSlowTapsAreNot() {
        XCTAssertEqual(pairs([0...80, 481...500]), [false, false])
        XCTAssertEqual(pairs([0...80, 900...950, 1100...1150]), [false, false, true], "The last two belong together")
    }

    func testAThirdTapStartsANewPair() {
        XCTAssertEqual(pairs([0...80, 200...280, 400...480, 600...680]), [false, true, false, true])
    }
}
