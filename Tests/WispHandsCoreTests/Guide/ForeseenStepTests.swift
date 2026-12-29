import CoreGraphics
import WispCore
import WispHandsCore
import XCTest

/// Going on without asking Claude: only if there is no doubt about the control.
final class ForeseenStepTests: XCTestCase {
    private static let app = FrontApp(name: "Pages", bundleID: "com.apple.Pages", window: "Essay", pid: 7)

    private func step(_ kind: String, _ name: String) -> ForeseenStep { ForeseenStep(ends: [.click], kind: kind, name: name, words: "Now \(name).") }

    private func list(_ entries: [(ElementKind, String)], app: FrontApp? = app, isCut: Bool = false, states: Set<ElementState> = [], isOnTop: Bool = false) -> ElementList {
        ElementList(app: app, elements: entries.enumerated().map {
            ScreenElement(id: ElementID($0 + 1), kind: $1.0, name: $1.1, states: states, frame: CGRect(x: 0, y: $0 * 30, width: 80, height: 20), isOnTop: isOnTop)
        }, isCut: isCut)
    }

    private func isFound(_ step: ForeseenStep, in list: ElementList) -> Bool { step.find(in: list, after: self.list([])) != nil }

    func testItIsFoundByKindAndName() {
        let menu = list([(.item, "Export To…"), (.item, "Print…"), (.button, "PDF")])
        XCTAssertEqual(step("item", "Export To").find(in: menu, after: list([]))?.name, "Export To…")
        XCTAssertTrue(isFound(step("", "PDF"), in: menu))
        XCTAssertFalse(isFound(step("item", "PDF"), in: menu))
        XCTAssertFalse(isFound(step("menu", "Print"), in: menu), "A word that the list does not know is no kind")
    }

    func testWithAnyDoubtItIsNot() {
        XCTAssertFalse(isFound(step("item", "PDF"), in: list([(.item, "PDF"), (.item, "PDF")])), "Two")
        XCTAssertFalse(isFound(step("item", "PDF"), in: list([(.item, "PDF")], states: [.dimmed])), "Dimmed")
        XCTAssertFalse(isFound(step("button", "PDF"), in: list([(.button, "PDF")], isCut: true)), "A second one may have been left out")
        XCTAssertTrue(isFound(step("item", "PDF"), in: list([(.item, "PDF")], isCut: true, isOnTop: true)), "What an open menu holds is never left out")
        XCTAssertFalse(isFound(step("item", "PDF"), in: list([(.item, "PDF")], app: FrontApp(name: "Mail", bundleID: "com.apple.mail"))), "Another app")
        XCTAssertFalse(isFound(step("button", "Page 2"), in: list([(.button, "Page 1")])), "The number is all that tells them apart")
    }

    func testClaudeLooksFirstAtWhatCannotBeTakenBack() {
        for name in ["Send", "Send Now", "Pay $49.00", "Buy Now", "Place Order", "Delete", "Delete Photo", "Empty Trash", "Remove", "Submit", "Publish", "Sign", "Subscribe", "Löschen", "Senden", "Post", "Erase Disk"] {
            XCTAssertFalse(isFound(step("button", name), in: list([(.button, name)])), name)
        }
        for name in ["Export To", "Save", "Next", "Design", "Send to Back", "Share", "Sign In", "Don't Send"] {
            XCTAssertTrue(isFound(step("button", name), in: list([(.button, name)])), name)
        }
    }

    // MARK: - How far

    private let course = GuideCourse(goal: "Export as PDF", steps: [GuideStep(number: 1)], ahead: [
        ForeseenStep(ends: [.click], kind: "item", name: "Export To", words: "Now Export To."), ForeseenStep(ends: [.click], kind: "item", name: "PDF", words: "And PDF."),
        ForeseenStep(ends: [.click], kind: "button", name: "Next", words: "Click Next."),
    ])
    private let click = StepProof.Sign.click(at: .zero, count: 1, isRight: false)

    func testTheNextOneComesNextWhateverElseIsThere() {
        XCTAssertEqual(course.nextThere(in: list([(.item, "Export To"), (.button, "Next")]), after: list([]), signs: [click, click]), 1)
        XCTAssertEqual(course.nextThere(in: list([(.button, "Print")]), after: list([]), signs: [click]), 0)
        XCTAssertEqual(GuideCourse(goal: "A").nextThere(in: list([(.item, "PDF")]), after: list([]), signs: [click]), 0)
    }

    /// The first click was the step at hand, so there has to be one for each step that is left out.
    func testTheyHaveDoneSeveralAtOnce() {
        let dialog = list([(.button, "Next")])
        XCTAssertEqual(course.nextThere(in: dialog, after: list([]), signs: [click, click, click]), 3)
        XCTAssertEqual(course.nextThere(in: dialog, after: list([]), signs: [click, click]), 0, "Too few clicks: perhaps Claude was wrong about one of them")
        XCTAssertEqual(course.nextThere(in: dialog, after: dialog, signs: [click, click, click]), 0, "It was there all the time, so it says nothing")
    }
}
