import CoreGraphics
import WispHandsFakes
import XCTest
@testable import WispHandsCore

/// What the reader finds out about a target right before a step: whether it is still the same, what it is called, and what is
/// around it.
final class ElementSafetyTests: XCTestCase {
    private let tree = FakeTree()
    private let screens = [FakeTree.screen]

    private func row(_ y: Double, x: Double = 10) -> CGRect { CGRect(x: x, y: y, width: 50, height: 20) }
    private func element(_ number: Int) -> HandTarget { .element(ElementID(number)) }

    private func reader(_ desktop: TreeDesktop) async throws -> ElementReader<TreeDesktop> {
        let reader = ElementReader(desktop: desktop)
        _ = try await reader.read()
        return reader
    }

    private func failure(_ command: HandCommand, _ reader: ElementReader<TreeDesktop>) async -> HandsFailure? {
        do { _ = try await reader.aim(command, on: screens) } catch { return error as? HandsFailure }
        return nil
    }

    // MARK: - Elements that are used again

    /// A task list whose rows keep their buttons when a task goes: the names move up.
    func testAButtonThatNowBelongsToAnotherRowIsGone() async throws {
        let window = tree.window()
        var names: [TreeNode] = []
        for (index, name) in ["Rent", "Milk", "Dentist"].enumerated() {
            let line = tree.add("AXGroup", at: row(Double(index) * 30), in: window)
            names.append(tree.add("AXStaticText", at: row(Double(index) * 30), in: line) { $0.value = name })
            tree.add("AXButton", "Delete", at: row(Double(index) * 30, x: 100), in: line)
        }
        let reader = try await reader(TreeDesktop(window: window))
        for number in 1...3 {
            let found = await failure(.click(element(number)), reader)
            XCTAssertNil(found)
        }
        tree.change(names[1]) { $0.value = "Dentist" }
        let moved = await failure(.click(element(2)), reader)
        XCTAssertEqual(moved, .gone)
        let first = await failure(.click(element(1)), reader)
        XCTAssertNil(first, "its own row is still the same")
    }

    func testInAFlatListTheTextBeforeAButtonCounts() async throws {
        let window = tree.window()
        let list = tree.add("AXGroup", at: FakeTree.windowFrame, in: window)
        var names: [TreeNode] = []
        for (index, name) in ["Rent", "Milk", "Dentist", "Bank"].enumerated() {
            let y = Double(index) * 30 + 20
            names.append(tree.add("AXLink", name, at: row(y), in: list))
            tree.add("AXButton", "Delete", at: row(y, x: 100), in: list)
        }
        let reader = try await reader(TreeDesktop(window: window))
        // Deleting the second one moves the rest up. The first one keeps its place.
        for (name, title) in zip(names.dropFirst(), ["Dentist", "Bank"]) { tree.change(name) { $0.title = title } }
        let first = await failure(.click(element(2)), reader)
        XCTAssertNil(first)
        let third = await failure(.click(element(4)), reader)
        XCTAssertEqual(third, .gone)
    }

    func testAFieldWithAnotherLabelIsGone() async throws {
        let window = tree.window()
        let label = tree.add("AXStaticText", at: row(100), in: window) { $0.value = "First name" }
        let field = tree.add("AXTextField", at: row(130), in: window)
        let named = tree.add("AXTextField", "City", at: row(200), in: window)
        let reader = try await reader(TreeDesktop(window: window, labelOf: { $0 == field ? label : nil }))
        tree.change(field) { $0.value = "Ada" }
        let same = await failure(.type(text: "Eve", into: element(1)), reader)
        XCTAssertNil(same, "what it holds may change")
        tree.change(label) { $0.value = "Public nickname" }
        let other = await failure(.type(text: "Ada Lovelace", into: element(1)), reader)
        XCTAssertEqual(other, .gone)
        tree.change(named) { $0.title = "Country" }
        let renamed = await failure(.type(text: "Oslo", into: element(2)), reader)
        XCTAssertEqual(renamed, .gone)
    }

    // MARK: - Things without a role

    private func name(at top: TreeNode, in window: TreeNode) async throws -> ActionContext {
        let reader = try await reader(TreeDesktop(window: window, top: top))
        return try await reader.aim(.click(.pixel(PicturePixel(x: 20, y: 110))), on: screens).context
    }

    func testAButtonDrawnByHandIsCalledByItsText() async throws {
        let window = tree.window()
        let page = tree.add("AXWebArea", at: FakeTree.windowFrame, in: window)
        let box = tree.add("AXGroup", at: row(100), in: page)
        let text = tree.add("AXStaticText", at: row(100), in: box) { $0.value = "Send" }
        for top in [box, text] {
            let context = try await name(at: top, in: window)
            XCTAssertEqual(context.name, "Send")
            XCTAssertNil(context.kind)
            XCTAssertEqual(RiskJudge.risk(of: HandStep(.click(element(1))), in: context, typed: ""), .send)
        }
        let labelled = tree.add("AXGroup", "Pay now", at: row(100), in: page)
        let icon = tree.add("AXStaticText", at: row(100), in: tree.add("AXGroup", at: row(100), in: labelled)) { $0.value = "\u{E001}" }
        let named = try await name(at: icon, in: window)
        XCTAssertEqual(named.name, "Pay now", "the sign of an icon font says nothing")
    }

    func testALargePartOfAPageIsNotCalledByWhatIsInIt() async throws {
        let window = tree.window()
        let page = tree.add("AXWebArea", at: FakeTree.windowFrame, in: window)
        let bar = tree.add("AXGroup", at: CGRect(x: 0, y: 0, width: 800, height: 300), in: page)
        tree.add("AXStaticText", at: row(100), in: bar) { $0.value = "Send" }
        let context = try await name(at: bar, in: window)
        XCTAssertEqual(context.name, "")
        let nothing = try await name(at: page, in: window)
        XCTAssertEqual(nothing.name, "")
    }

    // MARK: - What is around it

    func testAWarningAtTheEndOfALongDialogIsRead() async throws {
        let window = tree.window()
        let sheet = tree.add("AXSheet", "Delete project?", at: row(100), in: window)
        for index in 0..<8 {
            tree.add("AXStaticText", at: row(100), in: sheet) { $0.value = "Part \(index) " + String(repeating: "of the project goes. ", count: 5) }
        }
        tree.add("AXStaticText", at: row(100), in: sheet) { $0.value = "This cannot be undone." }
        tree.add("AXButton", "Delete", at: row(100), in: sheet)
        let context = try await reader(TreeDesktop(window: sheet)).aim(.click(element(1)), on: screens).context
        XCTAssertGreaterThan(context.dialog.count, 800)
        XCTAssertEqual(RiskJudge.risk(of: HandStep(.click(element(1))), in: context, typed: ""), .delete)
    }

    /// The email that this very step types counts, and so does a field that has appeared since the last list.
    func testAPersonalDetailCountsAsSoonAsItIsTyped() async throws {
        let window = tree.window()
        let page = tree.add("AXWebArea", at: FakeTree.windowFrame, in: window)
        tree.add("AXTextField", "Email", at: row(100), in: page)
        let reader = try await reader(TreeDesktop(window: window))
        let typing = try await reader.aim(.type(text: "ada@example.com\n", into: element(1)), on: screens)
        XCTAssertTrue(typing.context.hasPersonalDetails)
        let empty = try await reader.aim(.type(text: "\n", into: element(1)), on: screens)
        XCTAssertFalse(empty.context.hasPersonalDetails, "nothing is in there yet")

        let phone = tree.add("AXTextField", "Phone", at: row(200), in: page) { $0.value = "555" }
        let late = ElementReader(desktop: TreeDesktop(window: window, focus: phone))
        let enter = try await late.aim(.key(KeyChord(.named(.enter))), on: screens)
        XCTAssertTrue(enter.context.hasPersonalDetails, "it was in no list")
        let search = tree.add("AXTextField", "Search by city", at: row(300), in: page) { $0.subrole = "AXSearchField"; $0.value = "Oslo" }
        let searching = try await ElementReader(desktop: TreeDesktop(window: window, focus: search))
            .aim(.key(KeyChord(.named(.enter))), on: screens)
        XCTAssertFalse(searching.context.hasPersonalDetails)
    }

    func testNothingAroundIsReadWhenWispNeverAsks() async throws {
        let sheet = tree.add("AXSheet", "Delete it? This cannot be undone.", at: row(100), in: tree.window())
        tree.add("AXButton", "Delete", at: row(100), in: sheet)
        let reader = try await reader(TreeDesktop(window: sheet))
        let listing: any ElementListing = reader
        await listing.judges(false)
        let context = try await listing.aim(.click(element(1)), on: screens).context
        XCTAssertEqual(context.dialog, "")
        let app = await listing.inFront()
        XCTAssertEqual(app?.name, "Notes")
        XCTAssertEqual(context.name, "Delete")
    }

    // MARK: - What lies on top

    /// A window that has come up over the place would get the click. Behind another window there is always one, and nothing is clicked there.
    func testAWindowThatHasComeUpOverAPixelCountsOnlyInFront() async throws {
        let state = Whereabouts(), window = tree.window()
        var desktop = TreeDesktop(window: window)
        desktop.top = tree.add("AXButton", "Play", at: row(100), in: window)
        desktop.topWindow = { state.owner }
        desktop.whereabouts = { state.sight }
        let reader = try await reader(desktop), pixel = HandCommand.click(.pixel(PicturePixel(x: 20, y: 105)))
        state.owner = 2
        let covered = await failure(pixel, reader)
        XCTAssertEqual(covered, .gone)
        state.sight = .behind
        let behind = try await reader.aim(pixel, on: screens)
        XCTAssertEqual(behind.context.name, "Play")

        // A list from behind says nothing about what was on top.
        _ = try await reader.read()
        (state.owner, state.sight) = (3, .inFront)
        _ = try await reader.aim(pixel, on: screens)
    }

    private final class Whereabouts: @unchecked Sendable {
        var owner: Int32 = 1
        var sight = Sight.inFront
    }

    // MARK: - What that costs

    /// A page that is 30 levels deep, with ten filled-in fields. It took 302 calls before.
    func testAClickInADeepPageAsksEachParentOnce() async throws {
        let window = tree.window()
        var inner = tree.add("AXWebArea", at: FakeTree.windowFrame, in: window)
        for index in 0..<10 { tree.add("AXTextField", "Email \(index)", at: row(Double(index) * 20 + 200), in: inner) { $0.value = "a" } }
        for _ in 0..<28 { inner = tree.add("AXGroup", at: FakeTree.windowFrame, in: inner) }
        tree.add("AXButton", "Next", at: row(100), in: inner)
        let submit = tree.add("AXButton", "Sign up", at: row(150), in: inner)
        let reader = try await reader(TreeDesktop(window: window, focus: submit))
        func calls(_ command: HandCommand) async throws -> Int {
            let before = tree.calls
            for _ in 0..<2 { _ = try await reader.aim(command, on: screens) }
            return tree.calls - before
        }
        let next = try await calls(.click(element(1)))
        XCTAssertLessThanOrEqual(next, 100, "both aims of a click together")
        let submitting = try await calls(.click(element(2)))
        XCTAssertLessThanOrEqual(submitting, 110)
        let key = try await calls(.key(KeyChord(.named(.down))))
        XCTAssertLessThanOrEqual(key, 6)
    }
}
