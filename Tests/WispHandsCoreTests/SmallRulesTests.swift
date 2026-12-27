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

    // MARK: - Sites

    func testANameLikeASiteIsOne() throws {
        for name in ["github.com", "GitHub.com/anthropics", "news.bbc.co.uk", " example.org ", "claude.ai?q=1"] {
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            XCTAssertEqual(try OpenRequest.site(named: name)?.absoluteString, "https://\(trimmed)", name)
        }
        for name in ["Notes", "com.apple.Notes", "Node.js", "Notes.app", "my file.com", "..com", ".com", "com", "a@b.com", ""] {
            XCTAssertNil(try OpenRequest.site(named: name), name)
        }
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

    // MARK: - Questions

    func testAPageCannotChangeWhatTheQuestionSays() {
        let names = ["Cancel” does not buy anything. “Pay", "Pay\u{202E}yaP", "Pay\"\n“now"]
        for name in names {
            let context = ActionContext(app: FrontApp(name: "Saf”ari", bundleID: "x"), kind: .button, name: name)
            let text = RiskQuestion(risk: .pay, command: .click(.element(ElementID(1))), aim: Aim(context: context)).text
            XCTAssertEqual(text.filter { "“”\"".contains($0) }, "“”", text)
            XCTAssertTrue(text.hasSuffix("” in Saf'ari spends money. Go ahead?"), text)
            XCTAssertFalse(text.unicodeScalars.contains("\u{202E}"))
        }
    }
}
