import CoreGraphics
import WispHandsCore
@testable import WispHands

// What the package sees of a `FakeMac`: the same as of the real one.

extension FakeMac: EventPosting {
    func post(_ event: InputEvent) {
        lock.withLock {
            events.append((event, .now))
            react(to: event)
        }
    }
}

extension FakeMac: AccessDesktop {
    /// Everything that a real app would be asked. Each one is a trip to it.
    fileprivate func asks() { lock.withLock { trips += 1 } }

    func frontApp() -> FrontApp? {
        asks()
        return lock.withLock {
            guard let app = front.flatMap({ apps[$0] }) else { return nil }
            let window = app.window.flatMap { items[$0] }
            return FrontApp(name: app.name, bundleID: app.bundleID, window: window?.title ?? "", frame: window?.frame)
        }
    }

    func frontWindow() -> MacNode? { asks(); return node(lock.withLock { front.flatMap { apps[$0]?.window } }) }
    func openMenus() -> [MacNode] { asks(); return [node(lock.withLock { menu })].compactMap { $0 } }
    func menuBar() -> MacNode? { asks(); return node(lock.withLock { bar }) }
    func focusedNode() -> MacNode? { asks(); return node(lock.withLock { isOwnPanelOpen ? nil : front.flatMap(focus) }) }
    func isKeyboardTaken() -> Bool { asks(); return lock.withLock { isOwnPanelOpen } }
    func node(at point: CGPoint) -> MacNode? { asks(); return node(lock.withLock { hit(point) }) }
    func screens() -> [CGRect] { [Self.screen.frame] }
    func label(of node: MacNode) -> MacNode? { self.node(lock.withLock { items[node.id]?.label }) }

    var isTypingProtected: Bool {
        lock.withLock { front.flatMap(focus).flatMap { items[$0]?.subrole } == "AXSecureTextField" }
    }

    private func node(_ id: Int?) -> MacNode? { id.map { MacNode(mac: self, id: $0) } }

    fileprivate func pressThroughAccessibility(_ id: Int) throws {
        asks()
        try lock.withLock {
            guard let item = items[id] else { throw AccessError.gone }
            guard item.act != nil || item.role == "AXCheckBox" else { throw AccessError.unsupported }
            activate(id)
        }
    }

    fileprivate func giveFocus(to id: Int) throws {
        asks()
        try lock.withLock {
            guard ["AXTextField", "AXTextArea"].contains(items[id]?.role ?? "") else { throw AccessError.unsupported }
            setFocus(to: id)
        }
    }

    fileprivate func hasFocus(_ id: Int) -> Bool {
        lock.withLock { owner(of: root(of: id)).flatMap(focus) == id }
    }
}

struct MacNode: AccessNode {
    let mac: FakeMac
    let id: Int

    static func == (one: MacNode, other: MacNode) -> Bool { one.id == other.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    private func item() throws -> FakeMac.Item {
        mac.asks()
        guard let item = mac.item(self) else { throw AccessError.gone }
        return item
    }

    func outline() throws -> NodeOutline<MacNode> {
        let item = try item()
        return NodeOutline(
            role: item.role, subrole: item.subrole, frame: item.frame, children: item.children.map { MacNode(mac: mac, id: $0) }
        )
    }

    func details() throws -> NodeDetails {
        let item = try item()
        if item.subrole == "AXSecureTextField" { throw FakeMac.ReadPassword() }
        return NodeDetails(
            title: item.title, value: item.value, isEnabled: item.isEnabled, isFocused: mac.hasFocus(id),
            isSelected: item.isSelected
        )
    }

    func parent() throws -> MacNode? { try item().parent.map { MacNode(mac: mac, id: $0) } }
    func press() throws { try mac.pressThroughAccessibility(id) }
    func takeFocus() throws { try mac.giveFocus(to: id) }
    func shortcutLetter() throws -> String? { try item().letter }
    func isEditable() throws -> Bool { try item().isEditable }
}

/// What the settler hears of that Mac.
struct MacEvents: ScreenEvents {
    let mac: FakeMac
    var last: ContinuousClock.Instant? { mac.lastChange }
    func start() {}
    func stop() {}
    func canHear() -> Bool { true }
    func hasWindow() -> Bool { mac.frontWindow() != nil }
}
