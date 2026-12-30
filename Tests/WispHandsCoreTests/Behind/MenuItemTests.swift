import XCTest
@testable import WispHandsCore

final class MenuItemTests: XCTestCase {
    private func chord(_ text: String) throws -> KeyChord { try XCTUnwrap(KeyChord(parsing: text), text) }

    func testAShortcutIsReadAsAppsWriteIt() throws {
        let facts = { (letter: String?, code: Int?, bits: Int) in MenuItemFacts(title: "x", letter: letter, code: code, modifiers: MenuItemFacts.modifiers(bits)) }
        let same: [(String, MenuItemFacts)] = [
            ("cmd+s", facts("S", nil, 0)), ("cmd+shift+s", facts("S", nil, 1)), ("cmd+option+w", facts("W", nil, 2)), ("ctrl+f", facts("F", nil, 12)),
            ("cmd+delete", facts("\u{8}", 51, 0)), ("cmd+down", facts("\u{F701}", 125, 0)), ("f5", facts("\u{F708}", 96, 8)), ("cmd+,", facts(",", nil, 0)),
            ("cmd+return", facts("\r", nil, 0)),
        ]
        for (text, item) in same { XCTAssertTrue(item.has(try chord(text)), text) }
        let others: [(String, MenuItemFacts)] = [
            ("cmd+s", facts("S", nil, 1)), ("cmd+s", facts("A", nil, 0)), ("ctrl+f", facts("F", nil, 28)), ("cmd+s", facts(nil, nil, 0)), ("cmd+up", facts("\u{F701}", 125, 0)),
        ]
        for (text, item) in others { XCTAssertFalse(item.has(try chord(text)), text) }
    }

    func testOnlyShortcutsAreLookedFor() throws {
        for text in ["cmd+s", "ctrl+f", "f5", "cmd+delete"] { XCTAssertTrue(try chord(text).mayBeInMenu, text) }
        for text in ["s", "shift+s", "return", "cmd+ctrl+q", "cmd+space", "down"] { XCTAssertFalse(try chord(text).mayBeInMenu, text) }
    }

    // MARK: - Finding one

    private final class Counter: @unchecked Sendable { var outlines = 0, items = 0 }

    private struct Node: AccessNode {
        let id: String, role: String, facts: MenuItemFacts, children: [Node], counter: Counter

        static func == (one: Node, other: Node) -> Bool { one.id == other.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
        func outline() -> NodeOutline<Node> { counter.outlines += 1; return NodeOutline(role: role, children: children) }
        func details() -> NodeDetails { NodeDetails(title: facts.title) }
        func menuItem() -> MenuItemFacts { counter.items += 1; return facts }
        func parent() -> Node? { nil }
        func press() {}
        func takeFocus() {}
    }

    private let counter = Counter()

    private func item(_ title: String, _ letter: String? = nil, isEnabled: Bool = true, holds: [Node] = []) -> Node {
        let menu = Node(id: title + " menu", role: "AXMenu", facts: MenuItemFacts(title: ""), children: holds, counter: counter)
        return Node(
            id: title, role: "AXMenuItem", facts: MenuItemFacts(title: title, isEnabled: isEnabled, letter: letter, modifiers: letter == nil ? [] : .command),
            children: holds.isEmpty ? [] : [menu], counter: counter
        )
    }

    private func bar(_ titles: Node...) -> Node { Node(id: "bar", role: "AXMenuBar", facts: MenuItemFacts(title: ""), children: titles, counter: counter) }

    func testMenusAreReadOnlyUntilItIsFoundAndThenRemembered() throws {
        let bar = bar(item("Apple", holds: [item("Lock", "L")]), item("File", holds: [item("Save", "S")]), item("Edit", holds: [item("Find", holds: [item("Find Next", "G")])]))
        var shelf = MenuShelf<Node>()
        let find = { (shelf: inout MenuShelf<Node>, letter: Character) in
            try shelf.item(for: KeyChord(.character(letter), .command), of: 1, in: { bar }, until: .now + .seconds(5), now: { .now })?.name
        }
        XCTAssertEqual(try find(&shelf, "s"), "Save")
        XCTAssertEqual(counter.items, 1, "the menu behind it was not read")
        XCTAssertEqual(try find(&shelf, "s"), "Save")
        XCTAssertEqual(counter.items, 2, "only looked at once more")
        XCTAssertEqual(try find(&shelf, "g"), "Find Next", "in a menu inside a menu")
        let read = counter.outlines
        XCTAssertNil(try find(&shelf, "l"), "that menu belongs to macOS")
        XCTAssertNil(try find(&shelf, "l"))
        XCTAssertEqual(counter.outlines, read, "nothing is read twice in a row for one that is not there")
    }

    func testTheOneThatCanBeUsedCountsAndNoTimeMeansNoAnswer() throws {
        let bar = bar(item("Apple"), item("File", holds: [item("Close Tab", "W", isEnabled: false), item("Close Window", "W")]))
        var shelf = MenuShelf<Node>()
        let chord = KeyChord(.character("w"), .command)
        XCTAssertNil(try shelf.item(for: chord, of: 1, in: { bar }, until: .now - .seconds(1), now: { .now }))
        XCTAssertEqual(try shelf.item(for: chord, of: 1, in: { bar }, until: .now + .seconds(5), now: { .now })?.name, "Close Window")
    }

    // MARK: - Judging it

    private func context(_ name: String, app: String = "com.apple.finder", hasTyped: Bool = false) -> ActionContext {
        var context = ActionContext(app: FrontApp(name: "App", bundleID: app)).after(fillingIn: false, typing: hasTyped)
        context.extras.shortcut = ShortcutItem(name: name, item: FocusMark(name))
        return context
    }

    func testAShortcutIsJudgedByTheNameOfItsItem() throws {
        let judge = { (context: ActionContext) in RiskJudge.risk(of: HandStep(.key(try self.chord("cmd+shift+d"))), in: context, typed: "") }
        for (name, risk) in [("Empty Trash…", Risk.delete), ("Send", .send), ("Delete Immediately…", .delete), ("Papierkorb entleeren", .delete), ("Buy Now", .pay)] {
            XCTAssertEqual(try judge(context(name)), risk, name)
            let clicked = ActionContext(app: context(name).app, kind: .item, name: name)
            XCTAssertEqual(RiskJudge.risk(of: HandStep(.menu(["File", name])), in: clicked, typed: ""), risk, "the same as by its name")
        }
        for name in ["New Folder", "Move to Trash", "Send to Back", "Close"] { XCTAssertNil(try judge(context(name)), name) }
        XCTAssertEqual(try judge(context("Post", hasTyped: true)), .send)
    }

    func testTheQuestionNamesTheItemAndAYesHoldsForNoOther() throws {
        let command = HandCommand.key(try chord("cmd+shift+delete")), first = context("Empty Trash…")
        XCTAssertEqual(RiskQuestion(risk: .delete, command: command, aim: Aim(context: first)).name, "Empty Trash…")
        XCTAssertTrue(first.isSamePlace(as: context("Empty Trash…")))
        XCTAssertFalse(first.isSamePlace(as: context("Erase All")))
    }
}
