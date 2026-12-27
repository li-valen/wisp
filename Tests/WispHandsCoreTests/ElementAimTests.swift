import CoreGraphics
import XCTest
@testable import WispHandsCore

final class ElementAimTests: XCTestCase {
    private let tree = FakeTree()
    private let screens = [FakeTree.screen]
    private let first = HandTarget.element(ElementID(1))

    private func row(_ y: Double) -> CGRect { CGRect(x: 10, y: y, width: 50, height: 20) }

    private func reader(_ desktop: TreeDesktop) async throws -> ElementReader<TreeDesktop> {
        let reader = ElementReader(desktop: desktop)
        _ = try await reader.read()
        return reader
    }

    private func expect(
        _ failure: HandsFailure, _ command: HandCommand, _ reader: ElementReader<TreeDesktop>, line: UInt = #line
    ) async {
        do {
            _ = try await reader.aim(command, on: screens)
            XCTFail("expected \(failure)", line: line)
        } catch { XCTAssertEqual(error as? HandsFailure, failure, line: line) }
    }

    // MARK: - Elements

    func testAimsWhereTheElementIsNow() async throws {
        let window = tree.window()
        let save = tree.add("AXButton", "Save", at: row(100), in: window)
        let reader = try await reader(TreeDesktop(window: window))
        tree.change(save) { $0.frame = CGRect(x: 780, y: 300, width: 100, height: 20) }
        let aim = try await reader.aim(.click(first), on: screens)
        XCTAssertEqual(aim.point, CGPoint(x: 790, y: 310), "the middle of the part inside the window")
        XCTAssertEqual(aim.label, "Save")
        XCTAssertEqual(aim.context.kind, .button)
        XCTAssertEqual(aim.context.app?.name, "Notes")
    }

    func testAnElementThatCannotBeUsedSaysWhy() async throws {
        let window = tree.window()
        let save = tree.add("AXButton", "Save", at: row(100), in: window)
        let reader = try await reader(TreeDesktop(window: window))
        await expect(.gone, .click(.element(ElementID(9))), reader)
        tree.change(save) { $0.isEnabled = false }
        await expect(.dimmed, .click(first), reader)
        _ = try await reader.aim(.scroll(.down, at: first), on: screens)
        tree.change(save) { $0.isEnabled = true; $0.frame = self.row(700) }
        await expect(.offScreen, .click(first), reader)
        tree.change(save) { $0.error = .busy }
        await expect(.notAnswering, .click(first), reader)
        tree.change(save) { $0.error = .gone }
        await expect(.gone, .click(first), reader)
        tree.change(save) { $0.error = .notAllowed }
        await expect(.system("Wisp has no Accessibility permission"), .click(first), reader)
    }

    func testAnElementThatBecameAnotherOneIsGone() async throws {
        let window = tree.window()
        let list = tree.add("AXTable", at: FakeTree.windowFrame, in: window)
        let text = tree.add("AXStaticText", at: row(10), in: tree.add("AXRow", at: row(10), in: list)) { $0.value = "Monday" }
        let button = tree.add("AXButton", "Next", at: row(100), in: window)
        let field = tree.add("AXTextField", "", at: row(200), in: window) { $0.placeholder = "Name" }
        let reader = try await reader(TreeDesktop(window: window))
        tree.change(text) { $0.value = "Tuesday" }
        await expect(.gone, .click(first), reader)
        tree.change(button) { $0.title = "Pay now" }
        await expect(.gone, .click(.element(ElementID(2))), reader)
        tree.change(field) { $0.placeholder = ""; $0.value = "Ada" }
        _ = try await reader.aim(.click(.element(ElementID(3))), on: screens)
        tree.change(field) { $0.subrole = "AXSecureTextField" }
        await expect(.gone, .click(.element(ElementID(3))), reader)
    }

    func testAsksAnAppAgainThatIsBusyForAMoment() async throws {
        let window = tree.window()
        let save = tree.add("AXButton", "Save", at: row(100), in: window)
        let reader = try await reader(TreeDesktop(window: window, top: save))
        for target in [first, .pixel(PicturePixel(x: 20, y: 110))] {
            tree.change(save) { $0.busyCalls = 2 }
            let aim = try await reader.aim(.click(target), on: screens)
            XCTAssertEqual(aim.context.name, "Save")
        }
    }

    // MARK: - Pixels

    func testAPixelIsNamedByTheControlAroundIt() async throws {
        let window = tree.window()
        let button = tree.add("AXButton", "Send", at: row(100), in: window)
        let icon = tree.add("AXImage", at: row(100), in: tree.add("AXGroup", at: row(100), in: button))
        let reader = try await reader(TreeDesktop(window: window, top: icon))
        let aim = try await reader.aim(.click(.pixel(PicturePixel(x: 20, y: 110))), on: screens)
        XCTAssertEqual(aim.point, CGPoint(x: 20.5, y: 110.5))
        XCTAssertEqual(aim.context.name, "Send")
        await expect(.offScreen, .click(.pixel(PicturePixel(x: 20, y: 110, screen: 2))), reader)
        await expect(.offScreen, .click(.pixel(PicturePixel(x: 1600, y: 0))), reader)
    }

    func testAPixelWorksInAnAppThatSaysNothing() async throws {
        let reader = try await reader(TreeDesktop(topError: .busy))
        let aim = try await reader.aim(.click(.pixel(PicturePixel(x: 0, y: 0))), on: screens)
        XCTAssertEqual(aim.point, CGPoint(x: 0.5, y: 0.5))
        XCTAssertNil(aim.context.kind)
    }

    func testADragHasTwoEnds() async throws {
        let window = tree.window()
        tree.add("AXButton", "Card", at: row(100), in: window)
        let reader = try await reader(TreeDesktop(window: window))
        let aim = try await reader.aim(.drag(from: first, to: .pixel(PicturePixel(x: 500, y: 500))), on: screens)
        XCTAssertEqual(aim.point, CGPoint(x: 35, y: 110))
        XCTAssertEqual(aim.end, CGPoint(x: 500.5, y: 500.5))
        XCTAssertEqual(aim.label, "Card")
    }

    // MARK: - Typing

    func testNeverTypesIntoAPasswordField() async throws {
        let window = tree.window()
        let password = tree.add("AXTextField", at: row(100), in: window) { $0.subrole = "AXSecureTextField" }
        let reader = try await reader(TreeDesktop(window: window, focus: password, top: password))
        await expect(.passwordField, .type(text: "x", into: first), reader)
        await expect(.passwordField, .type(text: "x", into: .pixel(PicturePixel(x: 20, y: 110))), reader)
        await expect(.passwordField, .type(text: "x"), reader)
        for keys in ["a", "shift+a", "option+a", "space"] {
            await expect(.passwordField, .key(try XCTUnwrap(KeyChord(parsing: keys))), reader)
        }
        for keys in ["return", "tab", "escape", "cmd+w"] {
            let aim = try await reader.aim(.key(try XCTUnwrap(KeyChord(parsing: keys))), on: screens)
            XCTAssertEqual(aim.context.kind, .password)
        }
        let click = try await reader.aim(.click(first), on: screens)
        XCTAssertEqual(click.label, "", "the user types there after the click")
    }

    func testProtectedTypingIsOnlyAllowedInAnOrdinaryField() async throws {
        let window = tree.window()
        let field = tree.add("AXTextField", "Title", at: row(100), in: window)
        for focus in [nil, window] {
            let reader = try await reader(TreeDesktop(window: window, focus: focus, isTypingProtected: true))
            await expect(.passwordField, .type(text: "x"), reader)
        }
        let reader = try await reader(TreeDesktop(window: window, focus: field, isTypingProtected: true))
        let aim = try await reader.aim(.type(text: "x"), on: screens)
        XCTAssertEqual(aim.context.name, "Title")
        XCTAssertNil(aim.point, "nothing to click")
    }

    // MARK: - What a step may set off

    func testADialogIsReadOnlyForStepsThatSetSomethingOff() async throws {
        let window = tree.window()
        let sheet = tree.add("AXSheet", "Delete “Report”?", at: row(100), in: window)
        let group = tree.add("AXGroup", at: nil, in: sheet)
        for text in ["Delete “Report”?", "This cannot be undone."] {
            tree.add("AXStaticText", at: row(100), in: group) { $0.value = text }
        }
        tree.add("AXTextField", at: row(100), in: group) { $0.value = "typed" }
        let button = tree.add("AXButton", "OK", at: row(100), in: sheet)
        let reader = try await reader(TreeDesktop(window: sheet, focus: button))
        let enter = HandCommand.key(KeyChord(.named(.enter)))
        for command in [.click(.element(ElementID(2))), enter, .type(text: "a\n")] as [HandCommand] {
            let aim = try await reader.aim(command, on: screens)
            XCTAssertEqual(aim.context.dialog, "Delete “Report”? This cannot be undone.")
            let again = try await reader.aim(command, on: screens)
            XCTAssertEqual(aim, again)
        }
        let typing = try await reader.aim(.type(text: "a"), on: screens)
        XCTAssertEqual(typing.context.dialog, "")
        let unfocused = try await self.reader(TreeDesktop(window: sheet)).aim(enter, on: screens)
        XCTAssertEqual(unfocused.context.dialog, "Delete “Report”? This cannot be undone.")
    }

    func testPersonalDetailsCountOnceTheyAreFilledIn() async throws {
        let window = tree.window()
        let page = tree.add("AXWebArea", at: FakeTree.windowFrame, in: window)
        let address = tree.add("AXTextField", "Address and search bar", at: row(5), in: window) { $0.value = "example.com" }
        let email = tree.add("AXTextField", "Email *", at: row(100), in: page)
        let send = tree.add("AXButton", "Submit", at: row(200), in: page)
        let reader = try await reader(TreeDesktop(window: window))
        let click = HandCommand.click(.element(ElementID(3)))
        let empty = try await reader.aim(click, on: screens)
        XCTAssertFalse(empty.context.hasPersonalDetails)
        tree.change(email) { $0.value = "ada@example.com" }
        let filled = try await reader.aim(click, on: screens)
        XCTAssertTrue(filled.context.hasPersonalDetails)
        // Scrolled away and listed again without it.
        tree.change(email) { $0.frame = self.row(-300) }
        _ = try await reader.read()
        let scrolled = try await reader.aim(click, on: screens)
        XCTAssertTrue(scrolled.context.hasPersonalDetails)
        tree.change(email) { $0.error = .gone }
        let closed = try await reader.aim(click, on: screens)
        XCTAssertFalse(closed.context.hasPersonalDetails)
        XCTAssertTrue(tree.wasAsked(address) && tree.wasAsked(send))
    }

    // MARK: - Steps without a target

    func testScrollsTheMiddleOfTheWindow() async throws {
        let window = tree.window { $0.frame = CGRect(x: 1400, y: 0, width: 400, height: 600) }
        let aim = try await reader(TreeDesktop(window: window)).aim(.scroll(.down), on: screens)
        XCTAssertEqual(aim.point, CGPoint(x: 1500, y: 300))
        let without = try await reader(TreeDesktop())
        await expect(.system("the app in front shows no window to scroll"), .scroll(.down), without)
    }

    func testAMenuItemIsPointedToInTheMenuBarAndGetsItsFullTitle() async throws {
        let bar = tree.add("AXMenuBar", at: CGRect(x: 0, y: 0, width: 1600, height: 24))
        let file = tree.add("AXMenuBarItem", "File", at: CGRect(x: 100, y: 0, width: 40, height: 24), in: bar)
        let menu = tree.add("AXMenu", at: nil, in: file)
        for title in ["Save", "Save As…", "Delete Immediately…", "Export", "Exit"] {
            tree.add("AXMenuItem", title, at: nil, in: menu)
        }
        let reader = try await reader(TreeDesktop(bar: bar))
        let expected = [
            "save": "Save", "Save as...": "Save As…", "Delete": "Delete Immediately…", "Ex": "Ex", "Print": "Print",
        ]
        for (written, full) in expected {
            let aim = try await reader.aim(.menu(["file", written]), on: screens)
            XCTAssertEqual(aim.point, CGPoint(x: 120, y: 12))
            XCTAssertEqual(aim.context.kind, .item)
            XCTAssertEqual(aim.context.name, full)
        }
        let unknown = try await reader.aim(.menu(["Nothing", "Save"]), on: screens)
        XCTAssertNil(unknown.point)
    }

    func testOpeningAnAppAsksNothing() async throws {
        let long = String(repeating: "a", count: 60)
        let aim = try await ElementReader(desktop: TreeDesktop()).aim(.open(long), on: screens)
        XCTAssertEqual(aim.label.count, ListLimits.nameCharacters)
        XCTAssertNil(aim.point)
        XCTAssertEqual(tree.calls, 0)
    }
}
