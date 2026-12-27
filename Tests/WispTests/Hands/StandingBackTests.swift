import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Wisp's own windows and words while it acts: the panel, the question before a risky step, and how to stop it. No window opens here.
@MainActor
final class StandingBackTests: HandsTestCase {
    // MARK: - The question before a risky step

    /// It opens where the pointer may be, right before a click that was meant for something else.
    func testAClickInTheFirstMomentIsNoYes() {
        let keys = AnswerKeys(shownAt: 10, lastKeyAt: 0)
        XCTAssertFalse(keys.takesClick(at: 10.3))
        XCTAssertTrue(keys.takesClick(at: 10.75))
        let (next, _) = keys.pressing(isReturn: false, isRepeat: false, at: 10.6)
        XCTAssertTrue(next.takesClick(at: 10.8), "a key says nothing about the mouse")
    }

    func testTheQuestionComesUpOnTheScreenOfTheStep() {
        let pointer = CGPoint(x: 100, y: 100)
        let there = RiskQuestion(risk: .send, app: "Mail", name: "Send", place: CGPoint(x: 2000, y: 50))
        XCTAssertEqual(RiskPanel.place(of: there, pointer: pointer, mainHeight: 900), CGPoint(x: 2000, y: 850))
        XCTAssertEqual(RiskPanel.place(of: RiskQuestion(risk: .send, app: "Mail", name: "Send"), pointer: pointer, mainHeight: 900), pointer)
    }
}
