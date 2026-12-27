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
            guard let app = place?.app ?? front.flatMap({ apps[$0] }) else { return nil }
            let sight = whereabouts()
            let window = sight == .closed ? nil : place.map(\.window) ?? app.window
            let shown = window.flatMap { items[sheet(on: $0) ?? $0] }
            return FrontApp(
                name: app.name, bundleID: app.bundleID, window: window.flatMap { items[$0]?.title } ?? "", frame: shown?.frame, pid: app.pid,
                windowNumber: window, sight: sight
            )
        }
    }

    func frontWindow() -> MacNode? {
        asks()
        return node(lock.withLock {
            guard place != nil else { return front.flatMap { apps[$0]?.window }.map { sheet(on: $0) ?? $0 } }
            return whereabouts() == .closed ? nil : place?.window.map { sheet(on: $0) ?? $0 }
        })
    }

    func openMenus() -> [MacNode] {
        asks()
        return [node(lock.withLock { whereabouts() == .inFront ? menu : nil })].compactMap { $0 }
    }

    func menuBar() -> MacNode? { asks(); return node(lock.withLock { bar }) }

    func focusedNode() -> MacNode? {
        asks()
        return node(lock.withLock {
            guard let place else { return isOwnPanelOpen ? nil : front.flatMap(focus) }
            guard let app = apps[place.app.name] else { return nil }
            return (app.window ?? place.window).flatMap { app.focus[$0] }
        })
    }

    func isKeyboardTaken() -> Bool { asks(); return lock.withLock { isOwnPanelOpen } }

    func node(at point: CGPoint) -> MacNode? {
        asks()
        return node(lock.withLock {
            guard let place, whereabouts() != .inFront else { return hit(point) }
            return place.window.flatMap { hit(point, in: $0) }
        })
    }

    func screens() -> [CGRect] { [Self.screen.frame] }
    func label(of node: MacNode) -> MacNode? { self.node(lock.withLock { items[node.id]?.label }) }

    var isTypingProtected: Bool {
        lock.withLock {
            guard place == nil || place?.app.name == front else { return false }
            return front.flatMap(focus).flatMap { items[$0]?.subrole } == "AXSecureTextField"
        }
    }

    func showPage() { lock.withLock { shownPages += [place?.app.name ?? front].compactMap { $0 } } }

    // MARK: - The place of a task

    func work(in app: FrontApp?, window: MacNode?) {
        asks()
        lock.withLock {
            guard let app else { return place = nil }
            guard let now = apps.values.first(where: { $0.pid == app.pid }) else {
                let gone = App(name: app.name, bundleID: app.bundleID, pid: app.pid ?? 0)
                return place = (gone, app.windowNumber)
            }
            let listed = app.windowNumber.flatMap { number in window?.id ?? now.windows.first { $0 == number } }
            let before = place.flatMap { $0.app.pid == now.pid ? $0.window : nil }
            place = (now, listed ?? app.windowNumber ?? now.window ?? before ?? now.windows.last)
        }
    }

    func sight() -> Sight {
        asks()
        return lock.withLock(whereabouts)
    }

    /// As the window server and the app would answer. Holding the lock.
    private func whereabouts() -> Sight {
        guard let place else { return .inFront }
        guard let app = apps[place.app.name] else { return .closed }
        if front == app.name, app.window == nil || app.window == place.window { return .inFront }
        guard let window = place.window else { return .elsewhere }
        if items[window] == nil { return .closed }
        if minimized.contains(window) { return .hidden }
        return away.contains(window) ? .elsewhere : .behind
    }

    private func sheet(on window: Int) -> Int? { items[window]?.children.first { items[$0]?.role == "AXSheet" } }

    func isInWorkplace(_ node: MacNode) -> Bool {
        asks()
        return lock.withLock { place == nil || root(of: node.id) == place?.window }
    }

    func personsApp() -> FrontApp? {
        lock.withLock { front.flatMap { apps[$0] }.map { FrontApp(name: $0.name, bundleID: $0.bundleID, pid: $0.pid) } }
    }

    func lastVisit() -> ContinuousClock.Instant? {
        lock.withLock { place.flatMap { $0.app.name == front ? .now : touches.left[$0.app.name] } }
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

/// What the settler hears of that Mac: the app that the task works in, and what the whole screen shows.
struct MacEvents: ScreenEvents {
    let mac: FakeMac

    var last: ContinuousClock.Instant? { mac.lock.withLock { ["", mac.heard ?? ""].compactMap { mac.changes[$0] }.max() } }

    func start() { follow() }
    func stop() { mac.lock.withLock { mac.heard = nil } }

    func canHear() -> Bool {
        follow()
        return true
    }

    func hasWindow() -> Bool { mac.frontWindow() != nil }
    private func follow() { mac.lock.withLock { mac.heard = mac.place?.app.name ?? mac.front } }
}
