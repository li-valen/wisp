import CoreGraphics
import WispHandsCore
@testable import WispHands

// What elements of a `FakeMac` do by themselves, and which items of its menus work while their app is not active. Both as a test app has shown it.
extension FakeMac {
    /// Adds an item to a menu. The first one makes the menu bar, with the menu of macOS before it.
    @discardableResult
    func addItem(_ title: String, _ shortcut: KeyChord? = nil, to menu: String, isForApp: Bool = true, act: @escaping Action = { _ in }) -> MacNode {
        lock.withLock {
            if bar == nil { addMenu("Apple", [("Lock Screen", "q")]) { _ in } }
            let bar = MacNode(mac: self, id: bar ?? 0)
            let titles = items[bar.id]?.children ?? []
            let holder = titles.first { items[$0]?.title == menu }.map { MacNode(mac: self, id: $0) } ?? add("AXMenuBarItem", menu, at: CGRect(x: 60 * titles.count, y: 0, width: 50, height: 24), in: bar)
            let list = items[holder.id]?.children.first.map { MacNode(mac: self, id: $0) } ?? add("AXMenu", at: nil, in: holder)
            return add("AXMenuItem", title, at: nil, in: list) { item in
                if case let .character(letter)? = shortcut?.key { item.letter = letter.uppercased() }
                item.modifiers = shortcut?.modifiers ?? []
                (item.isForApp, item.act) = (isForApp, act)
            }
        }
    }

    /// Whether it is an item that only does something in the window that has the keys, and there is none.
    func isAsleep(_ id: Int) -> Bool {
        lock.withLock {
            guard let place, place.app.name != front, let item = items[id], item.role == "AXMenuItem", item.children.isEmpty else { return false }
            return root(of: id) == bar && !item.isForApp
        }
    }

    func offers(_ action: AccessAction, _ node: MacNode, _ act: @escaping Action) { change(node) { $0.offers[action] = act } }

    fileprivate func perform(_ action: AccessAction, _ id: Int) throws {
        asks()
        try lock.withLock {
            guard let item = items[id] else { throw AccessError.gone }
            guard let act = item.offers[action] else { throw AccessError.unsupported }
            act(self)
            react(to: id)
        }
    }

    fileprivate func change(_ id: Int, _ change: (inout Item) throws -> Void) throws {
        asks()
        try lock.withLock {
            guard var item = items[id] else { throw AccessError.gone }
            try change(&item)
            items[id] = item
            react(to: id)
        }
    }

    fileprivate func replaceSelection(in id: Int, with text: String) throws {
        let isAll = lock.withLock { selected == id }
        try change(id) { item in
            guard ["AXTextField", "AXTextArea"].contains(item.role) else { throw AccessError.unsupported }
            if !item.isDeaf { item.value = (isAll ? "" : item.value ?? "") + text }
        }
        lock.withLock { selected = nil }
    }
}

extension MacNode {
    func offered() throws -> Set<AccessAction> { Set(try item().offers.keys) }
    func perform(_ action: AccessAction) throws { try mac.perform(action, id) }
    func replaceSelection(with text: String) throws { try mac.replaceSelection(in: id, with: text) }

    func set(number: Double) throws {
        try mac.change(id) { item in
            guard item.role == "AXSlider" else { throw AccessError.unsupported }
            item.value = "\(number)"
        }
    }

    func menuItem() throws -> MenuItemFacts {
        let item = try item()
        return MenuItemFacts(
            title: item.title, isEnabled: item.isEnabled && !mac.isAsleep(id), letter: item.letter, modifiers: item.letter == nil ? [] : item.modifiers, mark: item.value
        )
    }
}
