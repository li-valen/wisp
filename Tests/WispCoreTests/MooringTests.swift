import WispCore
import XCTest

/// The few words by which a place on a page is found again.
final class MooringTests: XCTestCase {
    private func page(_ lines: [(String, CGFloat)]) -> ReadPage {
        ReadPage(size: CGSize(width: 1600, height: 1000), lines: lines.map { text, y in
            text.split(separator: " ").enumerated().map { ReadWord(String($1), CGRect(x: 100 + CGFloat($0) * 100, y: y, width: 80, height: 20)) }
        })
    }

    func testTheWordsInItComeFirst() {
        let page = page([("When a tun dries out", 100), ("it lasts for decades", 130)])
        let found = page.moorings(for: CGRect(x: 290, y: 98, width: 100, height: 24))
        XCTAssertEqual(found.map(\.text), ["tun", "When a tun dries out"], "and not what stands below: that can be in view when this is not")
        XCTAssertEqual(found.first?.place, CGRect(x: 300, y: 100, width: 80, height: 20))
    }

    func testWordsThatAreThereTwiceAreLeftToTheirLine() {
        let page = page([("the cost of time", 100), ("the cost of sleep", 400)])
        XCTAssertEqual(page.moorings(for: CGRect(x: 200, y: 400, width: 80, height: 20)).map(\.text), ["the cost of sleep"])
    }

    /// A picture or an arrow has what stands beside it.
    func testAPlaceWithoutWordsHasTheNearestOnes() {
        let page = page([("Sales this year", 100), ("Far away", 800)])
        XCTAssertEqual(page.moorings(for: CGRect(x: 100, y: 200, width: 400, height: 200)).map(\.text), ["Sales this year"])
        XCTAssertEqual(page.moorings(for: CGRect(x: 900, y: 420, width: 100, height: 100)), [], "What is far away can scroll by itself")
    }

    func testAreNeverMoreThanAFewWords() {
        let page = page([("one two three four five six seven eight nine ten", 100)])
        XCTAssertEqual(page.moorings(for: CGRect(x: 0, y: 90, width: 1600, height: 40)).first?.text, "one two three four five six seven eight")
    }
}
