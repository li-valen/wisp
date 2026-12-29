import XCTest
@testable import WispCore

final class GuideLineTests: XCTestCase {
    private func check(_ line: String, _ expected: GuideLine?, at place: UInt = #line) { XCTAssertEqual(GuideLine(line), expected, line, line: place) }

    func testTheGoalIsWrittenOnceAndSoIsTheEnd() {
        check("@guide \"Export as PDF\"", .goal("Export as PDF"))
        check("  @Guide \"Say \\\"hi\\\"\"  \r", .goal("Say \"hi\""))
        check("@guide Export as PDF", .goal("Export as PDF"))
        for line in ["@guide done", "@guide \"done\"", "@guide Done."] { check(line, .finished) }
        for line in ["@guide", "@guide \"\"", "@guide \" \"", "@guide \"Export", "@guide \"One\" \"Two\"", "@guidebook \"A\"", "guide \"A\""] { check(line, nil) }
    }

    func testHowAStepIsKnownToBeDone() {
        let ways: [(String, [GuideEnd])] = [
            ("click", [.click]), ("double", [.double]), ("right", [.right]), ("type", [.type]), ("hand", [.hand]), ("said", [.said]),
            ("see \"Export To\"", [.see("Export To")]), ("gone \"Export\"", [.gone("Export")]),
            ("click or see \"Export To\"", [.click, .see("Export To")]), ("type, or gone \"Export\"", [.type, .gone("Export")]),
            ("click or see item \"Export To\"", [.click, .see("Export To")]), ("Click OR said", [.click, .said]),
        ]
        for (words, ends) in ways { check("@until \(words)", .until(ends)) }
    }

    /// Any way is enough. So a line that means something else must not be taken for less than it says: the step would count as done too early.
    func testALineThatIsNotUnderstoodSaysNothing() {
        for words in ["", "see", "gone", "click and type", "click see", "click or", "or click", "\"Export\"", "see \"\"", "see \"Export", "press"] { check("@until \(words)", nil) }
    }

    func testAStepThatComesLater() {
        check(
            "@next click item \"Export To\" \"Now Export To, further down.\"",
            .next(ForeseenStep(ends: [.click], kind: "item", name: "Export To", words: "Now Export To, further down."))
        )
        check(
            "@next click or see \"Save As\" button \"Save\" \"Click Save.\"",
            .next(ForeseenStep(ends: [.click, .see("Save As")], kind: "button", name: "Save", words: "Click Save."))
        )
        check("@next type field \"Width\" \"Type 1920.\"", .next(ForeseenStep(ends: [.type], kind: "field", name: "Width", words: "Type 1920.")))
        check("@next click \"PDF\" \"And PDF.\"", .next(ForeseenStep(ends: [.click], kind: "", name: "PDF", words: "And PDF.")))
        check("@next click menu item \"PDF\" \"And PDF.\"", .next(ForeseenStep(ends: [.click], kind: "item", name: "PDF", words: "And PDF.")))
    }

    func testTheSentenceMayStandWithoutQuotes() {
        check("@next click popup \"Schedule\" Open Schedule, further down.", .next(ForeseenStep(ends: [.click], kind: "popup", name: "Schedule", words: "Open Schedule, further down.")))
        check("@next click popup \"Schedule\" Open \"Schedule\"", nil)
    }

    /// Claude has written each of these.
    func testAKindInOtherWords() {
        for (written, kind) in [("menuitem", "item"), ("Menu Item", "item"), ("popup button", "button"), ("pop-up", "popup"), ("textfield", "field")] {
            guard case let .next(step)? = GuideLine("@next click \(written) \"PDF\" \"And PDF.\"") else { return XCTFail(written) }
            XCTAssertEqual(step.kind, kind, written)
        }
    }

    /// Without a way the kind says it.
    func testAStepWithoutAWay() {
        check("@next item \"PDF\" \"And PDF.\"", .next(ForeseenStep(ends: [.click], kind: "item", name: "PDF", words: "And PDF.")))
        check("@next field \"Name\" \"Type a name.\"", .next(ForeseenStep(ends: [.type], kind: "field", name: "Name", words: "Type a name.")))
        check("@next slider \"Warmth\" \"Drag it to your liking.\"", .next(ForeseenStep(ends: [.hand], kind: "slider", name: "Warmth", words: "Drag it to your liking.")))
    }

    func testAStepWithoutANameOrWordsIsNone() {
        for line in ["@next", "@next click", "@next click item", "@next click item \"PDF\"", "@next click item \"\" \"And PDF.\"", "@next click item \"PDF\" \"One\" \"Two\"", "@next click 212 4 \"PDF\" \"And PDF.\""] {
            check(line, nil)
        }
    }

    func testOtherLinesAreNone() {
        for line in ["", "@", "@circle 1 2 3 4 \"A\"", "@until", "Click next.", "@node next \"Next\"", "next click item \"A\" \"B\""] { check(line, nil) }
    }
}
