import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// The places where a guide meets the rest. As long as nobody is guided, nobody may notice them.
@MainActor
final class GuideSeamTests: XCTestCase {
    func testAReplyPassesWithoutTheLinesOfAGuide() {
        let desk = GuideDesk(), pieces = ["@cir", "cle 1 2 3 4 \"A\"\nOpen ", "", "the File menu.\n", "@un", "til click"]
        desk.replyBegins()
        XCTAssertEqual(pieces.map(desk.words(in:)).joined() + desk.lastWords(), pieces.dropLast(2).joined(), "Only the line of a guide is taken out")
        XCTAssertNil(desk.course)
        XCTAssertFalse(desk.mayMean("next"))
    }

    func testACourseIsAValue() {
        let step = GuideStep(number: 1, words: "Open the File menu.", ends: [.click, .see("Export To")])
        let course = GuideCourse(goal: "Export as PDF", steps: [step], ahead: [ForeseenStep(ends: [.click], kind: "item", name: "PDF", words: "And PDF.")])
        XCTAssertEqual(course.step, step)
        XCTAssertNil(GuideCourse(goal: "Export as PDF").step)
    }

    func testNothingIsProvedByNothing() {
        let list = ElementList(app: nil, elements: [])
        XCTAssertEqual(StepProof.of(.init(ends: [.said], control: nil, place: nil, before: list), after: [], now: list), .unknown)
    }
}
