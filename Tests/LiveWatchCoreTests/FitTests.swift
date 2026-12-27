import LiveWatchCore
import WispHandsCore
import XCTest

/// Whether the times still fit together after somebody has tuned one of them, here or in HANDS.md. How the parts work together
/// is in the tests of whole tasks.
final class FitTests: XCTestCase {
    func testTheTimesFitTogetherAndIntoThoseOfTheHands() {
        XCTAssertGreaterThanOrEqual(WatchTiming.still, WatchTiming.frameInterval * 2, "two pictures")
        XCTAssertGreaterThan(WatchTiming.frameWait, WatchTiming.frameInterval, "or a stream that is alive cannot answer")
        XCTAssertGreaterThan(WatchTiming.present, WatchTiming.frameWait)
        XCTAssertGreaterThanOrEqual(
            HandsTiming.settle(.endOfTurn).quiet, WatchTiming.present, "or a look could show what was there before the change"
        )
        XCTAssertLessThan(WatchTiming.firstSign, HandsTiming.settle(.after(.click(.element(ElementID(1))))).limit)
        XCTAssertLessThan(WatchTiming.longestMotion, HandsTiming.settle(.endOfTurn).limit)
        XCTAssertGreaterThan(WatchTiming.memory, WatchTiming.restlessStretch * WatchTiming.restlessStretches)
        XCTAssertGreaterThanOrEqual(WatchTiming.memory, HandsTiming.settle(.after(.wait())).limit)
    }
}
