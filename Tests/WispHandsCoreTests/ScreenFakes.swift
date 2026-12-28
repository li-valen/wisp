import CoreGraphics
import Foundation
@testable import WispHandsCore

/// A made-up screen. Unlike `FakeNode`, its elements know their parents, and can change, fail and go away. Counts the calls.
final class FakeTree: @unchecked Sendable {
    struct Item {
        var role: String
        var subrole = ""
        var frame: CGRect?
        var title = ""
        var placeholder = ""
        var value: String?
        var isEnabled = true
        var isFocused = false
        var isSelected = false
        var error: AccessError?
        /// How many calls it is too busy to answer.
        var busyCalls = 0
        var parent: Int?
        var children: [Int] = []
    }

    /// Reading the text of a password field.
    struct ReadPassword: Error {}

    private let lock = NSLock()
    private var items: [Int: Item] = [:]
    private var asked: [Int] = []
    private var time = ContinuousClock.now
    /// How long each call takes on the clock of the tree.
    private let callTime: Duration

    init(callTime: Duration = .zero) {
        self.callTime = callTime
    }

    var calls: Int { lock.withLock { asked.count } }
    var now: ContinuousClock.Instant { lock.withLock { time } }

    func wasAsked(_ node: TreeNode) -> Bool { lock.withLock { asked.contains(node.id) } }

    @discardableResult
    func add(
        _ role: String, _ title: String = "", at frame: CGRect? = CGRect(x: 10, y: 10, width: 50, height: 20),
        in parent: TreeNode? = nil, _ change: (inout Item) -> Void = { _ in }
    ) -> TreeNode {
        lock.withLock {
            var item = Item(role: role, frame: frame, title: title, parent: parent?.id)
            change(&item)
            let id = items.count + 1
            items[id] = item
            if let parent { items[parent.id]?.children.append(id) }
            return TreeNode(tree: self, id: id)
        }
    }

    func change(_ node: TreeNode, _ change: (inout Item) -> Void) {
        lock.withLock { if var item = items[node.id] { change(&item); items[node.id] = item } }
    }

    func item(_ node: TreeNode, isText: Bool = false) throws -> Item {
        try lock.withLock {
            asked.append(node.id)
            time += callTime
            guard let item = items[node.id] else { throw AccessError.gone }
            if let error = item.error { throw error }
            if item.busyCalls > 0 {
                items[node.id]?.busyCalls -= 1
                throw AccessError.busy
            }
            if isText, ElementKind.isPassword(role: item.role, subrole: item.subrole) { throw ReadPassword() }
            return item
        }
    }
}

struct TreeNode: AccessNode {
    let tree: FakeTree
    let id: Int

    static func == (one: TreeNode, other: TreeNode) -> Bool { one.id == other.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    func outline() throws -> NodeOutline<TreeNode> {
        let item = try tree.item(self)
        return NodeOutline(
            role: item.role, subrole: item.subrole, frame: item.frame,
            children: item.children.map { TreeNode(tree: tree, id: $0) }
        )
    }

    func details() throws -> NodeDetails {
        let item = try tree.item(self, isText: true)
        return NodeDetails(
            title: item.title, placeholder: item.placeholder, value: item.value, isEnabled: item.isEnabled,
            isFocused: item.isFocused, isSelected: item.isSelected
        )
    }

    func parent() throws -> TreeNode? { try tree.item(self).parent.map { TreeNode(tree: tree, id: $0) } }
    func press() {}
    func takeFocus() {}
}

extension TreeNode: ScrollingNode {
    /// The value of a scroll area stands for both of its bars.
    func scrollPosition(isVertical: Bool) throws -> Double? { try tree.item(self).value.flatMap(Double.init) }
}

struct TreeDesktop: AccessDesktop {
    var app: FrontApp? = FrontApp(name: "Notes", bundleID: "com.apple.Notes", window: "Groceries")
    var window: TreeNode?
    var windowError: AccessError?
    var menus: [TreeNode] = []
    var menusError: AccessError?
    var bar: TreeNode?
    var focus: TreeNode?
    var top: TreeNode?
    var topError: AccessError?
    var isTypingProtected = false
    var screenFrames: [CGRect] = []
    var controlsInPage: @Sendable (TreeNode) throws -> [TreeNode] = { _ in [] }
    var labelOf: @Sendable (TreeNode) throws -> TreeNode? = { _ in nil }
    /// Whose window is on top everywhere.
    var topWindow: @Sendable () -> Int32? = { nil }
    var whereabouts: @Sendable () -> Sight = { .inFront }

    func frontApp() -> FrontApp? {
        app.map { FrontApp(name: $0.name, bundleID: $0.bundleID, window: $0.window, frame: $0.frame, pid: $0.pid, sight: whereabouts()) }
    }
    func frontWindow() throws -> TreeNode? { if let windowError { throw windowError } else { return window } }
    func openMenus() throws -> [TreeNode] { if let menusError { throw menusError } else { return menus } }
    func menuBar() -> TreeNode? { bar }
    func focusedNode() -> TreeNode? { focus }
    func node(at point: CGPoint) throws -> TreeNode? { if let topError { throw topError } else { return top } }
    func screens() -> [CGRect] { screenFrames }
    func sight() -> Sight { whereabouts() }
    func windowOwners() -> WindowOwners? { topWindow().map { owner in WindowOwners { _ in owner } } }
    func controls(in page: TreeNode) throws -> [TreeNode] { try controlsInPage(page) }
    func label(of node: TreeNode) throws -> TreeNode? { try labelOf(node) }
}

extension FakeTree {
    static let windowFrame = CGRect(x: 0, y: 0, width: 800, height: 600)
    static let screen = ScreenFrame(
        number: 1, pixelWidth: 1600, pixelHeight: 1000, frame: CGRect(x: 0, y: 0, width: 1600, height: 1000)
    )

    func window(_ change: (inout Item) -> Void = { _ in }) -> TreeNode {
        add("AXWindow", "Groceries", at: Self.windowFrame, change)
    }
}
