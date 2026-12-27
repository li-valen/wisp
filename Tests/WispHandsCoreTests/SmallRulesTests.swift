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

    // MARK: - Pasting

    func testWhatPastes() {
        for title in ["Paste", "Paste and Match Style", "Einsetzen", "Einfügen", "Coller", "Pegar", "粘贴", "貼上"] {
            XCTAssertTrue(PasteItem.isPaste(title: title, letter: nil), title)
        }
        XCTAssertTrue(PasteItem.isPaste(title: "Lim inn", letter: "V"), "any language, by its shortcut")
        for title in ["Copy", "Clear Pasteboard", ""] { XCTAssertFalse(PasteItem.isPaste(title: title, letter: "C"), title) }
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
        let endings = (0..<200).map { _ in StepMark.random().text.dropFirst(StepMark.start.count) }
        for ending in endings {
            XCTAssertEqual(ending.count, 4)
            XCTAssertEqual(ending.first?.isNumber, true)
        }
        XCTAssertGreaterThan(Set(endings).count, 190, "a mail cannot try them all: with two signs there were 184")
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

    // MARK: - The last look before the end

    func testAPlanThatIsStoppedBeforeItsLastStepIsTakenBack() async throws {
        let poster = RecordingPoster()
        let runner = InputRunner(gate: InputGate(poster: poster), sleep: { _ in })
        let (start, end) = (CGPoint(x: 1, y: 1), CGPoint(x: 9, y: 9))
        let plan = InputPlanner.steps(for: .drag(from: .element(ElementID(1)), to: .element(ElementID(2))), aim: Aim(point: start, end: end))
        await assertThrows(HandsFailure.covered) { try await runner.run(plan) { throw HandsFailure.covered } }
        XCTAssertEqual(poster.events.suffix(2), [.drag(.left, to: start), .buttonUp(.left, at: start)])
        XCTAssertFalse(poster.events.contains(.buttonUp(.left, at: end)))
    }
}
