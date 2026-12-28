import CoreGraphics
import XCTest
@testable import WispHandsCore

final class ElementReaderTests: XCTestCase {
    private let tree = FakeTree()

    private func lines(_ list: ElementList) -> [String] {
        list.elements.map { element in
            let states = element.states.map(\.rawValue).sorted()
            return ([element.id.description, element.kind.rawValue, element.name, element.value.map { "=\($0)" }] + states)
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        }
    }

    private func row(_ y: Double, x: Double = 10) -> CGRect { CGRect(x: x, y: y, width: 50, height: 20) }

    func testListsControlsInReadingOrderWithTheirStates() async throws {
        let window = tree.window()
        let group = tree.add("AXGroup", at: nil, in: window)
        tree.add("AXTextArea", at: row(100), in: window) { $0.value = "Milk\nEggs"; $0.isFocused = true }
        tree.add("AXStaticText", "Not listed", at: row(60), in: window)
        tree.add("AXCheckBox", "Done", at: row(41, x: 100), in: group) { $0.value = "1" }
        tree.add("AXButton", "Share", at: row(40), in: group) { $0.isEnabled = false }
        tree.add("AXPopUpButton", at: row(140), in: window) { $0.value = "Body" }
        tree.add("AXButton", at: row(180), in: window) { $0.subrole = "AXCloseButton" }
        let list = try await ElementReader(desktop: TreeDesktop(window: window)).read()
        XCTAssertEqual(lines(list), [
            "e1 button Share dimmed", "e2 checkbox Done on", "e3 area =Milk Eggs focused", "e4 popup =Body",
        ])
        XCTAssertEqual(list.app?.name, "Notes")
        XCTAssertFalse(list.isCut)
    }

    /// Marks on these stay when the page under the toolbar is scrolled.
    func testWhatDoesNotScrollIsKnown() async throws {
        let window = tree.window()
        let bar = tree.add("AXToolbar", at: CGRect(x: 0, y: 0, width: 800, height: 60), in: window)
        tree.add("AXButton", "Share", at: row(10), in: bar)
        let scroll = tree.add("AXScrollArea", at: CGRect(x: 0, y: 100, width: 400, height: 300), in: window)
        tree.add("AXButton", "In a list", at: row(120), in: tree.add("AXGroup", at: nil, in: scroll))
        let page = tree.add("AXWebArea", at: CGRect(x: 400, y: 100, width: 400, height: 300), in: window)
        tree.add("AXButton", "On a page", at: row(140, x: 420), in: page)
        let sheet = tree.add("AXSheet", at: CGRect(x: 200, y: 200, width: 300, height: 200), in: window)
        tree.add("AXButton", "OK", at: row(220, x: 300), in: sheet)
        let list = try await ElementReader(desktop: TreeDesktop(window: window)).read()
        XCTAssertEqual(list.elements.filter(\.isFixed).map(\.name), ["Share"])
        XCTAssertEqual(list.elements.count, 4)
    }

    func testAnElementKeepsItsNumberForTheWholeTask() async throws {
        let window = tree.window()
        let save = tree.add("AXButton", "Save", at: row(100), in: window)
        let reader = ElementReader(desktop: TreeDesktop(window: window))
        _ = try await reader.read()
        tree.add("AXButton", "New", at: row(50), in: window)
        let second = try await reader.read()
        XCTAssertEqual(lines(second), ["e2 button New", "e1 button Save"])
        let found = await reader.node(for: ElementID(1))
        XCTAssertEqual(found, save)
        await reader.begin()
        let forgotten = await reader.node(for: ElementID(1))
        XCTAssertNil(forgotten)
        let third = try await reader.read()
        XCTAssertEqual(lines(third), ["e1 button New", "e2 button Save"])
    }

    /// One function says which, for lists and pictures alike.
    func testAnAppThatIsLeftOutIsNamedAndNothingInItIsRead() async throws {
        let window = tree.window()
        let button = tree.add("AXButton", "Show password", at: row(50), in: window)
        let reader = ElementReader(desktop: TreeDesktop(window: window), leavesOut: { $0 == "com.apple.Notes" })
        let list = try await reader.read()
        XCTAssertEqual(list.app?.name, "Notes")
        XCTAssertEqual([list.elements.count, list.isCut ? 1 : 0], [0, 1])
        XCTAssertFalse(tree.wasAsked(button) || tree.wasAsked(window))
        XCTAssertFalse(LeftOutApps.contains("com.apple.Notes"))
    }

    func testPasswordManagersAreLeftOut() {
        for id in [
            "com.1password.1password", "com.agilebits.onepassword7", "com.agilebits.onepassword-osx", "com.bitwarden.desktop", "org.keepassxc.keepassxc",
            "com.dashlane.dashlanephonefinal", "com.dashlane.Dashlane", "com.lastpass.LastPass", "me.proton.pass.electron", "ch.protonmail.pass",
            "com.apple.keychainaccess", "com.apple.Passwords", "com.apple.SecurityAgent",
        ] { XCTAssertTrue(LeftOutApps.contains(id), id) }
        for id in ["", "com.apple.Safari", "com.apple.systempreferences", "com.apple.mail"] { XCTAssertFalse(LeftOutApps.contains(id), id) }
    }

    func testNothingButThePlaceOfAPasswordFieldIsRead() async throws {
        let window = tree.window()
        let table = tree.add("AXTable", at: row(10), in: window)
        let tableRow = tree.add("AXRow", at: row(10), in: table)
        for parent in [window, tableRow] {
            let field = tree.add("AXTextField", "PIN", at: row(10), in: parent) {
                $0.subrole = "AXSecureTextField"
                $0.value = "1234"
            }
            tree.add("AXStaticText", at: row(10), in: field) { $0.value = "1234" }
        }
        // `FakeTree` throws an error that nothing catches when a password is read.
        let list = try await ElementReader(desktop: TreeDesktop(window: window, focus: window)).read()
        XCTAssertEqual(lines(list), ["e1 password", "e2 password"])
    }

    func testTheTextOfAPasswordFieldIsNeverAskedForWhoeverWantsIt() throws {
        let field = tree.add("AXSecureTextField", "PIN") { $0.value = "1234" }
        XCTAssertEqual(try NodeLooks<TreeNode>(nodes: 5).details(of: field), NodeDetails())
        XCTAssertThrowsError(try field.details()) { XCTAssertTrue($0 is FakeTree.ReadPassword) }
    }

    func testLeavesOutWhatCannotBeSeenAndDoesNotAskWhatIsInside() async throws {
        let window = tree.window()
        let scroll = tree.add("AXScrollArea", at: CGRect(x: 0, y: 100, width: 800, height: 200), in: window)
        tree.add("AXButton", "Half", at: CGRect(x: 0, y: 290, width: 50, height: 20), in: scroll)
        let below = tree.add("AXGroup", at: row(400), in: scroll)
        let hidden = tree.add("AXButton", "Hidden", at: row(400), in: below)
        let flat = tree.add("AXGroup", at: CGRect(x: 0, y: 900, width: 0, height: 0), in: scroll)
        tree.add("AXButton", "In a flat group", at: row(150), in: flat)
        let screen = CGRect(x: 20, y: 0, width: 1000, height: 1000)
        let reader = ElementReader(
            desktop: TreeDesktop(window: window, screenFrames: [screen])
        )
        let list = try await reader.read()
        XCTAssertEqual(lines(list), ["e1 button In a flat group", "e2 button Half"])
        XCTAssertEqual(list.elements.last?.frame, CGRect(x: 20, y: 290, width: 30, height: 10))
        XCTAssertFalse(tree.wasAsked(hidden))
    }

    func testAnOpenMenuSheetOrPopoverComesFirst() async throws {
        let window = tree.window()
        let opener = tree.add("AXButton", "Top", at: row(5), in: window)
        let popover = tree.add("AXPopover", at: CGRect(x: 0, y: 500, width: 900, height: 300), in: opener)
        let beyond = tree.add("AXButton", "Beyond the window", at: row(700), in: popover)
        let sheet = tree.add("AXSheet", at: row(300), in: window)
        tree.add("AXButton", "OK", at: row(300), in: sheet)
        let menu = tree.add("AXMenu", at: CGRect(x: 0, y: 400, width: 200, height: 200))
        tree.add("AXMenuItem", "Copy", at: row(420), in: menu)
        tree.add("AXMenuItem", "", at: row(440), in: menu)
        let closed = tree.add("AXMenu", at: nil, in: opener)
        tree.add("AXMenuItem", "Closed", at: row(20), in: closed)
        let list = try await ElementReader(desktop: TreeDesktop(window: window, menus: [menu], focus: beyond)).read()
        XCTAssertEqual(lines(list), ["e1 button OK", "e2 item Copy", "e3 button Beyond the window", "e4 button Top"])
    }

    func testARowIsNamedByItsText() async throws {
        let window = tree.window()
        let table = tree.add("AXOutline", at: CGRect(x: 0, y: 0, width: 400, height: 400), in: window)
        for (index, name) in ["Milk.txt", "Eggs.txt", ""].enumerated() {
            let place = CGRect(x: 0, y: Double(index) * 30, width: 400, height: 24)
            let row = tree.add("AXRow", at: place, in: table) { $0.isSelected = index == 0 }
            let cell = tree.add("AXCell", at: place, in: row)
            tree.add("AXImage", "document", at: place, in: cell)
            guard !name.isEmpty else { continue }
            tree.add("AXTextField", at: place, in: cell) { $0.value = name }
            tree.add("AXStaticText", at: place, in: tree.add("AXCell", at: place, in: row)) { $0.value = "4 KB" }
            tree.add("AXButton", "Share", at: place, in: cell)
        }
        let list = try await ElementReader(desktop: TreeDesktop(window: window)).read()
        XCTAssertEqual(lines(list), [
            "e1 row Milk.txt 4 KB selected", "e2 button Share", "e3 row Eggs.txt 4 KB", "e4 button Share", "e5 row document",
        ])
    }

    func testStopsWhenTheTimeIsUpWithWhatIsOnTop() async throws {
        let slow = FakeTree(callTime: .milliseconds(10))
        let window = slow.window()
        for index in 0..<50 { slow.add("AXButton", "\(index)", at: row(Double(index) * 10), in: window) }
        let menu = slow.add("AXMenu", at: row(0))
        slow.add("AXMenuItem", "Copy", at: row(0), in: menu)
        let reader = ElementReader(
            desktop: TreeDesktop(window: window, menus: [menu]), now: { slow.now }
        )
        let list = try await reader.read()
        XCTAssertEqual(list.elements.first?.name, "Copy")
        XCTAssertTrue(list.isCut)
        XCTAssertLessThanOrEqual(slow.calls, 16)
    }

    func testAsksALimitedNumberOfNodes() async throws {
        let window = tree.window()
        for _ in 0..<(ListLimits.nodes + 100) { tree.add("AXGroup", at: nil, in: window) }
        let list = try await ElementReader(desktop: TreeDesktop(window: window)).read()
        XCTAssertTrue(list.isCut)
        XCTAssertLessThanOrEqual(tree.calls, ListLimits.nodes)
    }

    func testIfThereAreTooManyTheFieldsStayAndTheOrderIsKept() async throws {
        let window = tree.window()
        for index in 0..<100 { tree.add("AXLink", "Link \(index)", at: row(Double(index) * 5), in: window) }
        tree.add("AXButton", "Send", at: row(580, x: 100), in: window)
        tree.add("AXTextArea", "Message", at: row(580), in: window)
        let list = try await ElementReader(desktop: TreeDesktop(window: window)).read()
        XCTAssertEqual(list.elements.count, ListLimits.elements)
        XCTAssertEqual(list.elements.suffix(2).map(\.name), ["Message", "Send"])
        XCTAssertEqual(list.elements.first?.name, "Link 0")
        XCTAssertEqual(list.elements.map(\.id.number), Array(1...80))
        XCTAssertTrue(list.isCut)
    }

    func testAnAppThatCannotBeReadGivesAnEmptyList() async throws {
        let none = try await ElementReader(desktop: TreeDesktop(app: nil)).read()
        XCTAssertEqual(none, ElementList(app: nil, elements: []))
        for error in [AccessError.busy, .notAllowed, .other(code: -25200)] {
            let list = try await ElementReader(desktop: TreeDesktop(windowError: error)).read()
            XCTAssertEqual(list.app?.name, "Notes")
            XCTAssertTrue(list.elements.isEmpty && list.isCut)
        }
    }

    func testOnePartThatDoesNotAnswerDoesNotCostTheRest() async throws {
        let window = tree.window()
        tree.add("AXGroup", in: window) { $0.error = .busy }
        tree.add("AXGroup", in: window) { $0.error = .gone }
        tree.add("AXButton", "Save", in: window)
        let list = try await ElementReader(desktop: TreeDesktop(window: window, menusError: .busy)).read()
        XCTAssertEqual(lines(list), ["e1 button Save"])
        XCTAssertTrue(list.isCut)
    }

    /// Some apps change once they are asked to show their page. A question must not do that to them.
    func testOnlyALaterLookOfATaskAsksForThePage() async throws {
        let log = CallLog()
        let reader = ElementReader(desktop: ShyDesktop(log: log))
        await reader.begin()
        _ = try await reader.read()
        XCTAssertEqual(log.all, [], "the question")
        _ = try await reader.read()
        XCTAssertEqual(log.all, ["show the page"], "the next turn of its task")
        await reader.begin()
        _ = try await reader.read()
        XCTAssertEqual(log.all, ["show the page"], "another question")
    }

    func testACancelledReadStops() async {
        let window = tree.window()
        let reader = ElementReader(desktop: TreeDesktop(window: window))
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await reader.read()
        }
        do {
            _ = try await task.value
            XCTFail("a cancelled read has to throw")
        } catch { XCTAssertTrue(error is CancellationError) }
    }
}

/// Notes when it is asked for its page.
private struct ShyDesktop: AccessDesktop {
    let log: CallLog

    func showPage() { log.add("show the page") }
    func frontApp() -> FrontApp? { FrontApp(name: "Chat", bundleID: "com.example.chat") }
    func frontWindow() -> FakeNode? { FakeNode(id: 1, role: "AXWindow") }
    func openMenus() -> [FakeNode] { [] }
    func menuBar() -> FakeNode? { nil }
    func focusedNode() -> FakeNode? { nil }
    func node(at point: CGPoint) -> FakeNode? { nil }
    var isTypingProtected: Bool { false }
}
