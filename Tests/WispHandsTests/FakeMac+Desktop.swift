import CoreGraphics
import Foundation
import WispHandsCore
@testable import WispHands

// What the package sees of a `FakeMac`: the same as of the real one.

extension FakeMac: EventPosting {
    func post(_ event: InputEvent) { post(event, to: .screen) }

    func post(_ event: InputEvent, to target: EventTarget) {
        lock.withLock {
            events.append((event, target, .now))
            switch target {
            case .screen: react(to: event)
            case let .process(app): react(to: event, sentTo: app)
            }
        }
    }
}

extension FakeMac: AccessDesktop {
    /// Everything that a real app would be asked. Each one is a trip to it, and `trips` is how many `MacDesktop` makes of it for a window in front.
    /// They were counted once with a real window.
    func asks(_ trips: Int = 1) { lock.withLock { self.trips += trips } }

    func frontApp() throws -> FrontApp? {
        asks(2)
        noteSight()
        if isHanging { throw AccessError.busy }
        return lock.withLock {
            guard let app = place?.app ?? front.flatMap({ apps[$0] }) else { return nil }
            let sight = whereabouts()
            let window = sight == .closed ? nil : place.map(\.window) ?? app.window
            let shown = window.flatMap { items[sheet(on: $0) ?? $0] }
            return FrontApp(
                name: app.name, bundleID: app.bundleID, window: window.flatMap { items[$0]?.title } ?? "", frame: shown?.frame, pid: app.pid,
                windowNumber: window ?? place?.window, sight: sight
            )
        }
    }

    func frontWindow() throws -> MacNode? {
        asks()
        if isHanging { throw AccessError.busy }
        return node(lock.withLock {
            guard place != nil else { return front.flatMap { apps[$0]?.window }.map { sheet(on: $0) ?? $0 } }
            return whereabouts() == .closed ? nil : place?.window.map { sheet(on: $0) ?? $0 }
        })
    }

    func openMenus() -> [MacNode] {
        asks(wasSeenInFront ? 7 : 8)
        lock.withLock { onList?(self) }
        return [node(lock.withLock { whereabouts() == .inFront || menu.map(root) == place?.window ? menu : nil })].compactMap { $0 }
    }

    func menuBar() -> MacNode? { asks(); return node(lock.withLock { bar }) }

    func focusedNode() -> MacNode? {
        asks(3)
        return node(lock.withLock {
            guard let place else { return isOwnPanelOpen ? nil : front.flatMap(focus) }
            guard let app = apps[place.app.name] else { return nil }
            return (app.window ?? place.window).flatMap { app.focus[$0] }
        })
    }

    func isKeyboardTaken() -> Bool { asks(); return lock.withLock { isOwnPanelOpen || quirks.isSpotlightOpen } }

    func node(at point: CGPoint) -> MacNode? {
        if !wasSeenInFront { asks() }
        asks()
        return node(lock.withLock {
            guard let place, whereabouts() != .inFront else { return hit(point) }
            return place.window.flatMap { hit(point, in: $0) }
        })
    }

    /// The window of another app that floats over everything belongs to nobody here.
    func windowOwners() -> WindowOwners? {
        WindowOwners { [self] point in
            lock.withLock {
                let top = ([floating].compactMap { $0 } + order).first { items[$0]?.frame?.contains(point) == true }
                return top.map { owner(of: $0).flatMap { apps[$0]?.pid } ?? 0 }
            }
        }
    }

    func screens() -> [CGRect] { [Self.screen.frame] }
    func label(of node: MacNode) -> MacNode? { self.node(lock.withLock { items[node.id]?.label }) }

    var isTypingProtected: Bool {
        lock.withLock {
            guard place == nil || place?.app.name == front else { return false }
            return front.flatMap(focus).flatMap { items[$0]?.subrole } == "AXSecureTextField"
        }
    }

    /// The task begins, and only from here on somebody hears what they type.
    func showPage() {
        lock.withLock {
            shownPages += [place?.app.name ?? front].compactMap { $0 }
            touches.typed = [:]
        }
    }

    // MARK: - The place of a task

    func work(in app: FrontApp?, window: MacNode?) {
        asks(2)
        lock.withLock {
            seenInFrontAt = nil
            guard let app else { return place = nil }
            guard let now = apps.values.first(where: { $0.pid == app.pid }) else {
                let gone = App(name: app.name, bundleID: app.bundleID, pid: app.pid ?? 0)
                return place = (gone, app.windowNumber)
            }
            let listed = app.windowNumber.flatMap { number in window.map { root(of: $0.id) } ?? now.windows.first { $0 == number } }
            let before = place.flatMap { $0.app.pid == now.pid ? $0.window : nil }
            place = (now, listed ?? app.windowNumber ?? now.window ?? before ?? now.windows.last)
        }
    }

    var isAppInFront: Bool { lock.withLock { place == nil || place?.app.name == front } }

    /// As the window server would say.
    func isInTheOpen() -> Bool {
        lock.withLock {
            guard let window = place?.window, let index = order.firstIndex(of: window), let frame = items[window]?.frame else { return false }
            return !order[..<index].contains { items[$0]?.frame?.intersects(frame) == true }
        }
    }

    /// Whether somebody has found the window in front a moment ago. Nobody asks again then.
    private var wasSeenInFront: Bool { lock.withLock { isAppInFront && seenInFrontAt.map { $0 + .milliseconds(100) > .now } ?? false } }
    private func noteSight() { lock.withLock { seenInFrontAt = whereabouts() == .inFront ? .now : nil } }

    func lastSight() throws -> Sight { wasSeenInFront ? .inFront : try sight() }

    func sight() throws -> Sight {
        asks()
        noteSight()
        if isHanging { throw AccessError.busy }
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

    func sheet(on window: Int) -> Int? { items[window]?.children.first { items[$0]?.role == "AXSheet" } }

    func isInWorkplace(_ node: MacNode) -> Bool {
        asks()
        return lock.withLock { place == nil || root(of: node.id) == place?.window }
    }

    func eventTarget() -> ProcessTarget? {
        lock.withLock {
            guard let place, let app = apps[place.app.name] else { return nil }
            return ProcessTarget(pid: app.pid, window: place.window.flatMap { order.contains($0) ? $0 : nil }, takesSingleLetters: app.isChromium)
        }
    }

    var pagesTakeClicks: Bool { lock.withLock { place?.app.isChromium ?? false } }

    func hasKeys() -> Bool {
        asks()
        return lock.withLock {
            guard let place, let app = apps[place.app.name] else { return false }
            return app.window.map { $0 == place.window } ?? (place.window.flatMap { app.focus[$0] } != nil)
        }
    }

    func takeKeys() { lock.withLock { if let place, let window = place.window { apps[place.app.name]?.window = window } } }

    func defaultButton() -> MacNode? { asks(2); return dialogButton(\.defaultButton) }
    func cancelButton() -> MacNode? { asks(2); return dialogButton(\.cancelButton) }

    private func dialogButton(_ which: KeyPath<Item, Int?>) -> MacNode? {
        node(lock.withLock {
            (place?.window ?? front.flatMap { apps[$0]?.window }).flatMap { items[sheet(on: $0) ?? $0]?[keyPath: which] }
        })
    }

    func hasFilePanel() -> Bool { lock.withLock { isFilePanelOpen } }

    func coveredWindow() -> Int? {
        lock.withLock { place.flatMap { $0.app.name != front && !isInTheOpen() && [.behind, .elsewhere].contains(whereabouts()) ? $0.window : nil } }
    }

    func refresh() { lock.withLock { if place?.app.isChromium == true { refreshes += 1 } } }

    func personsApp() -> FrontApp? {
        lock.withLock { front.flatMap { apps[$0] }.map { FrontApp(name: $0.name, bundleID: $0.bundleID, pid: $0.pid, since: frontSince) } }
    }

    func namedWindow() -> Int? {
        asks(2)
        return lock.withLock { place.flatMap { apps[$0.app.name]?.window } }
    }

    func apps(at places: [CGPoint]) -> [FrontApp]? {
        lock.withLock {
            isWindowServerDeaf ? nil : places.compactMap(hit).compactMap { owner(of: root(of: $0)) }.compactMap { apps[$0] }.map(named)
        }
    }

    func appWithKeys() -> FrontApp? { lock.withLock { (panelWithKeys ?? front).flatMap { apps[$0] }.map(named) } }

    private func named(_ app: App) -> FrontApp { FrontApp(name: app.name, bundleID: app.bundleID, pid: app.pid) }

    func lastVisit() -> ContinuousClock.Instant? {
        lock.withLock { place.flatMap { $0.app.name == front ? .now : touches.left[$0.app.name] } }
    }

    func lastTyping() -> ContinuousClock.Instant? {
        lock.withLock { place.flatMap { $0.app.name == front ? nil : touches.typed[$0.app.name] } }
    }

    func forgetTyping() { lock.withLock { if let place { touches.typed[place.app.name] = nil } } }

    private func node(_ id: Int?) -> MacNode? { id.map { MacNode(mac: self, id: $0) } }

    fileprivate func pressThroughAccessibility(_ id: Int) throws {
        asks()
        try lock.withLock {
            guard let item = items[id] else { throw AccessError.gone }
            guard item.act != nil || item.role == "AXCheckBox" else { throw AccessError.unsupported }
            if menuPressesHang, item.role == "AXPopUpButton" {
                activate(id)
                throw AccessError.busy  // it answers once its menu is closed
            }
            if owner(of: root(of: id)).flatMap({ apps[$0]?.isChromium }) == true, isInPage(id) { throw AccessError.unsupported }
            // An item that is meant for the window is dimmed while its app is not active, answers "ok" and does nothing.
            if isAsleep(id) { return }
            activate(id)
        }
    }

    private func isInPage(_ id: Int) -> Bool {
        var next: Int? = id
        while let id = next {
            if items[id]?.role == "AXWebArea" { return true }
            next = items[id]?.parent
        }
        return false
    }

    fileprivate func select(_ id: Int) throws {
        asks()
        try lock.withLock {
            guard items[id]?.role == "AXRow" else { throw AccessError.unsupported }
            if items[id]?.isDeaf == false { items[id]?.isSelected = true }
        }
    }

    fileprivate func selectAll(in id: Int) -> Bool {
        asks()
        return lock.withLock {
            if selected == id { return true }
            if items[id]?.isDeaf == false { selected = id }
            return false
        }
    }

    fileprivate func giveFocus(to id: Int) throws {
        asks()
        try lock.withLock {
            let role = items[id]?.role ?? "", takesIt = ["AXTextField", "AXTextArea"].contains(role) || role == "AXPopUpButton" && isInPage(id)
            guard takesIt, items[id]?.wantsClick == false else { throw AccessError.unsupported }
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

    func item() throws -> FakeMac.Item {
        mac.asks()
        guard let item = mac.item(self) else { throw AccessError.gone }
        if mac.isHanging, mac.isInWorkplace(self) { throw AccessError.busy }
        if item.role == "AXMenuItem", mac.quirks.itemTime > 0 { Thread.sleep(forTimeInterval: mac.quirks.itemTime) }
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
            title: item.title, value: item.value, isEnabled: item.isEnabled && !mac.isAsleep(id), isFocused: mac.hasFocus(id),
            isSelected: item.isSelected
        )
    }

    func parent() throws -> MacNode? { try item().parent.map { MacNode(mac: mac, id: $0) } }
    func press() throws { try mac.pressThroughAccessibility(id) }
    func takeFocus() throws { try mac.giveFocus(to: id) }
    func select() throws { try mac.select(id) }
    func selectAll() throws -> Bool { mac.selectAll(in: id) }
    func scrollIntoSight() throws { try mac.scrollIntoSight(id) }
    func dismiss() throws {
        guard mac.lock.withLock({ mac.menu == id }) else { throw AccessError.gone }
        mac.closeMenu()
    }
    func shortcutLetter() throws -> String? { try item().letter }
    func linkAddress() throws -> String? { try item().address }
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

    func hasWindow() -> Bool { mac.lock.withLock { mac.place?.window ?? mac.front.flatMap { mac.apps[$0]?.window } } != nil }
    private func follow() { mac.lock.withLock { mac.heard = mac.place?.app.name ?? mac.front } }
}
