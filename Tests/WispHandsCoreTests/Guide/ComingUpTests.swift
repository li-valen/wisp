import CoreGraphics
import WispHandsCore
import XCTest

final class ComingUpTests: XCTestCase {
    private static func app(_ pid: Int32 = 100, window: Int? = 7) -> FrontApp { FrontApp(name: "Editor", bundleID: "com.example.editor", window: "Notes", pid: pid, windowNumber: window) }

    private static func list(_ names: [(ElementKind, String, Bool)], in app: FrontApp? = app()) -> ElementList {
        ElementList(app: app, elements: names.enumerated().map { index, item in
            ScreenElement(id: ElementID(index + 1), kind: item.0, name: item.1, frame: CGRect(x: 10, y: 30 * index, width: 80, height: 24), isOnTop: item.2)
        })
    }

    private let page = list([(.button, "Bold", false)])
    private let menu = list([(.item, "Export as PDF…", true), (.item, "Print…", true), (.button, "Bold", false)])
    private let sheet = list([(.field, "Save As", true), (.button, "Save", true), (.button, "Bold", false)])

    func testASheetComesUpAndAMenuDoesNot() {
        XCTAssertTrue(sheet.hasComeUp(since: menu))
        XCTAssertTrue(sheet.hasComeUp(since: page))
        XCTAssertFalse(menu.hasComeUp(since: page), "Those come with every click")
        XCTAssertFalse(page.hasComeUp(since: menu))
    }

    func testWhatWasThereIsNoNews() {
        let more = Self.list([(.field, "Save As", true), (.button, "Save", true), (.popup, "Where", true)])
        XCTAssertFalse(sheet.hasComeUp(since: sheet))
        XCTAssertFalse(more.hasComeUp(since: sheet), "The same one, with the rest of it")
        XCTAssertFalse(page.hasComeUp(since: sheet), "It is gone")
    }

    func testAnotherWindowOfTheSameAppCounts() {
        XCTAssertTrue(Self.list([], in: Self.app(window: 8)).hasComeUp(since: page))
        XCTAssertFalse(Self.list([(.button, "Bold", false)], in: Self.app(window: nil)).hasComeUp(since: page), "Nobody knows")
    }

    /// They have gone to something else, and will be back.
    func testAnotherAppDoesNot() {
        XCTAssertFalse(Self.list([(.button, "Send", true)], in: Self.app(200, window: 9)).hasComeUp(since: page))
        XCTAssertFalse(Self.list([(.button, "Send", true)], in: nil).hasComeUp(since: page))
    }

    func testANameWithDotsAsksForMore() {
        for name in ["Export as PDF…", "Export To..."] { XCTAssertTrue(NamedControl(.item, name).asksForMore, name) }
        let cut = String(repeating: "a", count: ListLimits.nameCharacters - 1) + "…"
        for name in ["Export To", "", "Undo", cut] { XCTAssertFalse(NamedControl(.item, name).asksForMore, name) }
    }
}
