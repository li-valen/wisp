import WispCore
import XCTest

/// A word that stands out of everything around, on a clock that is made up.
final class LoudWordTests: XCTestCase {
    private let start = ContinuousClock.now

    /// Pieces of 100 ms, in decibels. Returns from when to when each word was found, in pieces.
    private func found(_ levels: [Double]) -> [ClosedRange<Int>] {
        var word = LoudWord(), all: [ClosedRange<Int>] = []
        for (index, level) in levels.enumerated() {
            word = word.hearing(level, until: start + .milliseconds(100 * (index + 1)))
            if let range = word.found { all.append(Int(start.duration(to: range.lowerBound) / .milliseconds(100)) ... Int(start.duration(to: range.upperBound) / .milliseconds(100))) }
        }
        return all
    }

    private func around(_ level: Double, _ count: Int) -> [Double] { (0 ..< count).map { level + Double($0 % 3) } }

    func testAWordIsFoundOnceAMomentAfterIt() {
        for room in [-60.0, -45, -38] { XCTAssertEqual(found(around(room, 10) + [-26, -24, -27] + around(room, 8)), [8 ... 15], "\(room)") }
    }

    func testNothingStandsOutOfSteadyTalkOrMusic() { XCTAssertEqual(found((0 ..< 60).map { -30 + Double($0 % 5) }), []) }
    func testALongSentenceIsNoWord() { XCTAssertEqual(found(around(-60, 10) + around(-26, 25) + around(-60, 5)), []) }

    /// "Wisp, stop": the second time both are in it.
    func testTwoWordsWithAPauseBetweenThem() { XCTAssertEqual(found(around(-60, 10) + [-26, -26, -58, -58, -58, -26, -26, -26] + around(-60, 5)).last, 8 ... 20) }
}
