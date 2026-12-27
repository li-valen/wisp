import CoreGraphics
import XCTest
@testable import WispHandsCore

/// Small rules that decide alone: which Return is a yes, what pastes, what a site is called, what a question shows.
final class SmallRulesTests: XCTestCase {
    // MARK: - Return as an answer

    private func isYes(shownAt: Double = 10, lastKeyAt: Double = 0, _ presses: (time: Double, isReturn: Bool)...) -> Bool {
        var keys = AnswerKeys(shownAt: shownAt, lastKeyAt: lastKeyAt)
        var isYes = false
        for press in presses { (keys, isYes) = keys.pressing(isReturn: press.isReturn, isRepeat: false, at: press.time) }
        return isYes
    }

    func testAReturnThatWasMeantForAnotherAppIsNoYes() {
        XCTAssertFalse(isYes((10.1, true)), "the question has only just come up")
        XCTAssertFalse(isYes(lastKeyAt: 9.9, (10.3, true)), "the user is typing")
        XCTAssertFalse(isYes((10.9, false), (11, true)), "still typing")
        XCTAssertFalse(isYes((10.2, true), (10.6, true)), "pressed again at once")
    }

    func testAReturnOnceTheQuestionWasReadIsAYes() {
        XCTAssertTrue(isYes((11, true)))
        XCTAssertTrue(isYes((10.2, true), (11, true)))
        XCTAssertFalse(isYes((12, false)))
        let held = AnswerKeys(shownAt: 0, lastKeyAt: 0).pressing(isReturn: true, isRepeat: true, at: 5)
        XCTAssertFalse(held.isYes)
    }

    // MARK: - The mark of a step

    func testTheMarkIsShortAndNeverLooksLikeADrawLine() throws {
        for _ in 0..<50 {
            let ending = StepMark.random().text.dropFirst(StepMark.start.count)
            XCTAssertEqual(ending.count, 2)
            XCTAssertEqual(ending.first?.isNumber, true)
        }
        XCTAssertEqual(StepMark.ofThisLaunch, StepMark.ofThisLaunch)
        XCTAssertNotEqual(StepMark.ofThisLaunch, .plain)
    }
}
