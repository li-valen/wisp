import WispCore
import XCTest

final class TapsInARowTests: XCTestCase {
    private let start = ContinuousClock.now

    /// Feeds in taps, each with its start and end in milliseconds, and tells how many were in a row each time.
    private func counts(_ taps: [ClosedRange<Int>], spending: Int? = nil) -> [Int] {
        var state = TapsInARow()
        return taps.enumerated().map { index, tap in
            let (next, count) = state.tapped(from: start + .milliseconds(tap.lowerBound), to: start + .milliseconds(tap.upperBound))
            state = index == spending ? next.spent : next
            return count
        }
    }

    func testTwoAndThreeQuickTaps() {
        XCTAssertEqual(counts([0...80, 200...290]), [1, 2])
        XCTAssertEqual(counts([0...80, 580...600]), [1, 2], "The longest gap still counts")
        XCTAssertEqual(counts([0...80, 200...280, 400...480]), [1, 2, 3])
    }

    func testSlowTapsAreNotInARow() {
        XCTAssertEqual(counts([0...80, 581...600]), [1, 1])
        XCTAssertEqual(counts([0...80, 900...950, 1100...1150]), [1, 1, 2], "The last two belong together")
    }

    /// Once they disagreed: the panel came up before a tap that would still have counted.
    func testThePanelNeverComesBeforeATapThatStillCounts() {
        for lag in [Duration.zero, ChordState.loneWait] {
            for gap in stride(from: 0, through: 1_000, by: 10) {
                guard counts([0...80, 200...280, 280 + gap ... 360 + gap]).last == 3 else { continue }
                XCTAssertGreaterThan(TapsInARow.wait(lag: lag), .milliseconds(gap) + lag, "\(gap) ms")
            }
        }
    }

    /// The clocks can differ by a moment. As long as the panel waits, the tap is the one that it waits for.
    func testATapThatThePanelWaitsForAlwaysCounts() {
        let two = TapsInARow().tapped(from: start, to: start + .milliseconds(80)).state.tapped(from: start + .milliseconds(300), to: start + .milliseconds(400)).state
        XCTAssertEqual(two.tapped(from: start + .milliseconds(940), to: start + .milliseconds(1_000), isAwaited: true).count, 3)
        XCTAssertEqual(two.tapped(from: start + .milliseconds(940), to: start + .milliseconds(1_000)).count, 1)
    }

    /// Somebody who taps once too often does not end what has just begun.
    func testAFourthTapDoesNothing() {
        XCTAssertEqual(counts([0...80, 200...280, 400...480, 600...680, 800...880]), [1, 2, 3, 0, 0])
        XCTAssertEqual(counts([0...80, 200...280, 400...480, 1200...1280]), [1, 2, 3, 1], "Later is another matter")
    }

    /// The first of three taps has ended hands-free. The other two do not open the panel and do not begin it anew.
    func testWhatFollowsATapThatHasDoneSomethingDoesNothing() {
        XCTAssertEqual(counts([0...80, 200...280, 400...480], spending: 0), [1, 0, 0])
    }
}
