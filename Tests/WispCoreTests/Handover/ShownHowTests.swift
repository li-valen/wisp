import WispCore
import XCTest

final class ShownHowTests: XCTestCase {
    private let shown = ShownHow(question: "How do I export this?", answer: "Click Share.", labels: ["Share", ""], app: "Preview", at: .now)

    func testItLastsThreeMinutes() {
        XCTAssertTrue(shown.isFresh(at: shown.shownAt))
        XCTAssertTrue(shown.isFresh(at: shown.shownAt + .seconds(179)))
        XCTAssertFalse(shown.isFresh(at: shown.shownAt + .seconds(180)))
    }

    func testMarksWithoutALabelAreLeftOutOfTheLabels() {
        XCTAssertEqual(shown.labels, ["Share"])
    }

    func testItKnowsWhetherItWasAHowTo() {
        XCTAssertTrue(shown.isHowTo)
        XCTAssertFalse(ShownHow(question: "Why does this line follow?", answer: "So.", labels: [], app: nil, at: .now).isHowTo)
    }
}
