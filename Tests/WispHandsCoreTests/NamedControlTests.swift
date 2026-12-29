import CoreGraphics
import WispHandsCore
import XCTest

/// Finding a control again by its kind and name.
final class NamedControlTests: XCTestCase {
    private func list(_ entries: [(ElementKind, String)], dimmed: Set<Int> = []) -> ElementList {
        ElementList(app: nil, elements: entries.enumerated().map { index, entry in
            ScreenElement(
                id: ElementID(index + 1), kind: entry.0, name: entry.1, states: dimmed.contains(index) ? [.dimmed] : [],
                frame: CGRect(x: 100, y: Double(index) * 30, width: 80, height: 20)
            )
        })
    }

    private func assertFinds(
        _ control: NamedControl, _ number: Int?, in entries: [(ElementKind, String)], _ message: String = "", line: UInt = #line
    ) {
        XCTAssertEqual(control.find(in: list(entries))?.id, number.map { ElementID($0) }, message, line: line)
    }

    func testOnlyCountsAndTimesMayChange() {
        let same: [(ElementKind, String, String)] = [
            (.button, "Save (3)", "Save (4)"), (.button, "Save (3)", "Save"), (.tab, "Inbox 12", "Inbox 1,013"),
            (.button, "Timer 4:59", "Timer 4:58"), (.item, "Undo [2]", "Undo [3]"), (.tab, "Chat (9+)", "Chat (10+)"),
            (.row, "Invoice 1041", "Invoice 1041"),
        ]
        for (kind, one, other) in same { XCTAssertTrue(ControlName.isSame(one, other, kind: kind), "\(one), \(other)") }
        let different: [(ElementKind, String, String)] = [
            (.row, "Invoice 1041", "Invoice 1042"), (.cell, "12:30", "13:30"), (.link, "Room (3)", "Room (4)"),
            (.button, "2", "3"), (.button, "Save (3)", "Delete (3)"), (.button, "5 seats left", "4 seats left"),
        ]
        for (kind, one, other) in different { XCTAssertFalse(ControlName.isSame(one, other, kind: kind), "\(one), \(other)") }
    }

    func testTheKindAndTheNameBothCount() {
        assertFinds(NamedControl(.button, "Save"), 2, in: [(.link, "Save"), (.button, "Save"), (.button, "Print")])
        assertFinds(NamedControl(.tab, "Save"), nil, in: [(.link, "Save"), (.button, "Save")])
        assertFinds(NamedControl(nil, "Print"), 3, in: [(.link, "Save"), (.button, "Save"), (.button, "Print")])
    }

    func testTwoWithTheSameNameAreAsGoodAsNone() {
        assertFinds(NamedControl(.button, "Edit"), nil, in: [(.button, "Edit"), (.button, "Edit")])
        assertFinds(NamedControl(nil, "Edit"), nil, in: [(.button, "Edit"), (.item, "Edit")])
        assertFinds(NamedControl(.button, "Edit"), nil, in: [(.button, "Edit (1)"), (.button, "Edit (2)")])
    }

    func testACountInTheNameMayChange() {
        assertFinds(NamedControl(.button, "Save"), 1, in: [(.button, "Save (3)"), (.button, "Print")])
        assertFinds(NamedControl(.tab, "Inbox 12"), 1, in: [(.tab, "Inbox 13"), (.tab, "Sent")])
        assertFinds(NamedControl(.row, "Invoice 1041"), nil, in: [(.row, "Invoice 1042")], "In a row the number says which one it is")
        assertFinds(NamedControl(.button, "2"), nil, in: [(.button, "1"), (.button, "3")])
    }

    func testTheExactNameComesFirst() {
        assertFinds(NamedControl(.button, "Page 2"), 2, in: [(.button, "Page 1"), (.button, "Page 2"), (.button, "Page 3")])
        assertFinds(NamedControl(.item, "Print…"), 2, in: [(.item, "Print"), (.item, "Print…")])
    }

    func testDotsAtTheEndSpacesAndCapitalsDoNotCount() {
        assertFinds(NamedControl(.item, "Export To"), 1, in: [(.item, "Export To…"), (.item, "Print…")])
        assertFinds(NamedControl(.item, "Export to..."), 1, in: [(.item, "Export  To "), (.item, "Print…")])
        assertFinds(NamedControl(.item, "…"), nil, in: [(.item, "..."), (.item, "")])
    }

    func testAnotherLanguageIsNoneAndItsOwnNameIsFound() {
        let german: [(ElementKind, String)] = [(.item, "Exportieren als…"), (.item, "Schließen"), (.button, "Ändern")]
        assertFinds(NamedControl(.item, "Export As…"), nil, in: german)
        assertFinds(NamedControl(.item, "Exportieren als"), 1, in: german)
        assertFinds(NamedControl(.button, "A\u{308}ndern"), 3, in: german, "The same letter, written in two parts")
    }

    func testADimmedOneIsFoundAndSaysSo() {
        let found = NamedControl(.button, "Save").find(in: list([(.button, "Save"), (.button, "Print")], dimmed: [0]))
        XCTAssertEqual(found?.states, [.dimmed])
    }

    func testANameThatClaudeGotCutOff() {
        let long = "Share this project with everybody in your organization"
        let cut = String(long.prefix(ListLimits.nameCharacters - 1)) + "…"
        assertFinds(NamedControl(.button, cut), 2, in: [(.button, "Share"), (.button, long)])
        assertFinds(NamedControl(.button, "Share…"), nil, in: [(.button, "Share this project"), (.button, long)])
        assertFinds(NamedControl(.button, cut), nil, in: [(.button, long + " today"), (.button, long)])
    }

    func testOneIsMadeFromAnElementWithAName() {
        let elements = list([(.button, "Save (3)"), (.button, " ")]).elements
        XCTAssertEqual(NamedControl(elements[0]), NamedControl(.button, "Save (3)"))
        XCTAssertNil(NamedControl(elements[1]))
    }
}
