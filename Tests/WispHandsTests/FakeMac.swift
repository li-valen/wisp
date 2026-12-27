import CoreGraphics
import Foundation
import WispHandsCore
@testable import WispHands

/// A made-up Mac for whole tasks: apps with windows that react to what is posted, as real ones do. The real reader, hands,
/// settler, gate and loop work on it. Everything runs under one lock that `act` and `onChange` may take again.
final class FakeMac: @unchecked Sendable {
    typealias Action = @Sendable (FakeMac) -> Void

    struct Item {
        var role: String
        var subrole = ""
        var title = ""
        var value: String?
        var frame: CGRect?
        var isEnabled = true
        var isSelected = false
        /// Whether it takes text although it is no field.
        var isEditable = false
        /// Of the shortcut of a menu item.
        var letter: String?
        /// The text next to it that says what it is for.
        var label: Int?
        /// What a click or a press sets off, on top of what every control of its kind does.
        var act: Action?
        fileprivate(set) var parent: Int?
        fileprivate(set) var children: [Int] = []
    }

    struct App {
        let name: String
        let bundleID: String
        var window: Int?
        /// What gets the focus when the app comes to the front.
        var focus: Int?
        var shortcuts: [KeyChord: Action] = [:]
    }

    /// Somebody read the text of a password field.
    struct ReadPassword: Error {}

    static let screen = ScreenFrame(
        number: 1, pixelWidth: 1600, pixelHeight: 1000, frame: CGRect(x: 0, y: 0, width: 1600, height: 1000)
    )

    private let lock = NSRecursiveLock()
    private var items: [Int: Item] = [:]
    private var apps: [String: App] = [:]
    private var front: String?
    private var focus: Int?
    private var isAllSelected = false
    private var menu: Int?
    /// A window of another app that stays on top of everything.
    private var floating: Int?
    private var bar: Int?
    private var pressed: (item: Int?, at: CGPoint)?
    private var events: [(event: InputEvent, time: ContinuousClock.Instant)] = []
    private var changed: ContinuousClock.Instant?
    private var links: [URL] = []
    private var drops: [String] = []
    /// Whether a window of Wisp's own has the keyboard, as its panel does.
    private var isOwnPanelOpen = false
    /// Runs after every change of a text or a control.
    private var onChange: Action?

    /// How long an app takes to open.
    let launchTime: Duration

    init(launchTime: Duration = .milliseconds(30)) {
        self.launchTime = launchTime
    }

    // MARK: - Setting it up

    /// Adds an app with a window. The first one is in front.
    @discardableResult
    func addApp(_ name: String, _ bundleID: String, window title: String, shortcuts: [KeyChord: Action] = [:]) -> MacNode {
        let window = add("AXWindow", title, at: CGRect(x: 0, y: 0, width: 1200, height: 900))
        lock.withLock {
            apps[name] = App(name: name, bundleID: bundleID, window: window.id, shortcuts: shortcuts)
            front = front ?? name
        }
        return window
    }

    @discardableResult
    func add(
        _ role: String, _ title: String = "", at frame: CGRect?, in parent: MacNode? = nil,
        _ change: (inout Item) -> Void = { _ in }
    ) -> MacNode {
        lock.withLock {
            let id = items.count + 1
            var item = Item(role: role, title: title, frame: frame)
            change(&item)
            item.parent = parent?.id
            items[id] = item
            if let parent { items[parent.id]?.children.append(id) }
            return MacNode(mac: self, id: id)
        }
    }

    func change(_ node: MacNode, _ change: (inout Item) -> Void) {
        lock.withLock {
            guard var item = items[node.id] else { return }
            change(&item)
            items[node.id] = item
            changed = .now
        }
    }

    func reacts(_ action: @escaping Action) { lock.withLock { onChange = action } }

    /// Opens a menu of its own on top of everything, as a pop-up button does.
    func openMenu(at place: CGPoint, _ choices: [String], chosen: @escaping @Sendable (FakeMac, String) -> Void) {
        lock.withLock {
            let frame = CGRect(x: place.x, y: place.y, width: 200, height: Double(choices.count) * 24)
            let menu = add("AXMenu", at: frame)
            for (index, choice) in choices.enumerated() {
                let row = CGRect(x: place.x, y: place.y + Double(index) * 24, width: 200, height: 24)
                add("AXMenuItem", choice, at: row, in: menu) { $0.act = { chosen($0, choice); $0.closeMenu() } }
            }
            self.menu = menu.id
            changed = .now
        }
    }

    func putFocus(on node: MacNode) {
        lock.withLock {
            (focus, isAllSelected) = (node.id, false)
            changed = .now
        }
    }

    /// The panel takes the keyboard, and the app that is in front stays in front.
    func openOwnPanel(_ isOpen: Bool) { lock.withLock { isOwnPanelOpen = isOpen } }

    /// The user goes to another app, or it comes up by itself.
    func switchTo(_ name: String) {
        lock.withLock {
            if let front { apps[front]?.focus = focus }
            (front, focus, isAllSelected, menu) = (name, apps[name]?.focus, false, nil)
            changed = .now
        }
    }

    /// Puts a small window of an app that is not in front over a place, such as a call.
    func float(_ title: String, at frame: CGRect) -> MacNode {
        let window = add("AXWindow", title, at: frame)
        lock.withLock { floating = window.id }
        return window
    }

    /// Gives every app a menu bar with one menu.
    func addMenu(_ title: String, _ choices: [(String, String?)], chosen: @escaping @Sendable (String) -> Void) {
        let bar = add("AXMenuBar", at: CGRect(x: 0, y: 0, width: 1200, height: 24))
        let menu = add("AXMenu", at: nil, in: add("AXMenuBarItem", title, at: CGRect(x: 60, y: 0, width: 40, height: 24), in: bar))
        for (choice, letter) in choices {
            add("AXMenuItem", choice, at: nil, in: menu) {
                $0.letter = letter
                $0.act = { _ in chosen(choice) }
            }
        }
        lock.withLock { self.bar = bar.id }
    }

    /// What Return and Space do on a button.
    func pressFocus() {
        lock.withLock { if let focus { activate(focus) } }
    }

    func closeMenu() {
        lock.withLock {
            menu = nil
            changed = .now
        }
    }

    // MARK: - Looking at it

    var frontName: String? { lock.withLock { front } }
    var posted: [InputEvent] { lock.withLock { events.map(\.event) } }
    var firstPost: ContinuousClock.Instant? { lock.withLock { events.first?.time } }
    var openedLinks: [URL] { lock.withLock { links } }
    /// What was let go of somewhere else than where it was picked up.
    var dropped: [String] { lock.withLock { drops } }
    var lastChange: ContinuousClock.Instant? { lock.withLock { changed } }

    func value(_ node: MacNode) -> String { lock.withLock { items[node.id]?.value ?? "" } }
    func item(_ node: MacNode) -> Item? { lock.withLock { items[node.id] } }
    func forgetEvents() { lock.withLock { events = [] } }

    // MARK: - Reacting

    private func react(to event: InputEvent) {
        switch event {
        case let .buttonDown(.left, place, _): pressed = (hit(place), place)
        case let .buttonUp(.left, place, _):
            defer { pressed = nil }
            guard let pressed, let item = pressed.item else { return }
            if pressed.at == place, hit(place) == item { return click(item) }
            if pressed.at != place { drops.append(items[item]?.title ?? "") }
        case let .text(text): insert(text)
        case let .keyDown(chord): press(chord)
        case .buttonDown, .buttonUp, .move, .drag, .keyUp, .scroll: break
        }
    }

    /// The control or text at that place. What was added last lies on top.
    private func hit(_ place: CGPoint) -> Int? {
        let window = front.flatMap { apps[$0]?.window }
        for root in [menu, floating, window].compactMap({ $0 }) {
            if let found = hit(place, in: root) { return found }
        }
        return nil
    }

    private func hit(_ place: CGPoint, in id: Int) -> Int? {
        guard let item = items[id], item.frame?.contains(place) ?? true else { return nil }
        for child in item.children.reversed() {
            if let found = hit(place, in: child) { return found }
        }
        return item.frame == nil ? nil : id
    }

    private func click(_ id: Int) {
        var next: Int? = id
        while let id = next, let item = items[id] {
            if ["AXTextField", "AXTextArea"].contains(item.role) {
                (focus, isAllSelected) = (id, false)
                return noteChange()
            }
            if item.act != nil || ["AXRow", "AXCheckBox"].contains(item.role) { return activate(id) }
            next = item.parent
        }
    }

    /// What a control does when it is clicked or pressed.
    private func activate(_ id: Int) {
        guard let item = items[id], item.isEnabled else { return }
        if item.role == "AXCheckBox" { items[id]?.value = item.value == "1" ? "0" : "1" }
        if item.role == "AXRow" { items[id]?.isSelected = true }
        item.act?(self)
        noteChange()
    }

    private func insert(_ text: String) {
        guard let focus else { return }
        let before = isAllSelected ? "" : items[focus]?.value ?? ""
        items[focus]?.value = before + text
        isAllSelected = false
        noteChange()
    }

    private func press(_ chord: KeyChord) {
        let isArea = focus.flatMap { items[$0]?.role } == "AXTextArea"
        switch chord {
        case KeyChord(.character("a"), .command): isAllSelected = focus != nil
        case KeyChord(.named(.enter)) where isArea: insert("\n")
        case KeyChord(.named(.tab)) where !isArea: focusNext()
        case KeyChord(.named(.delete)) where isAllSelected: insert("")
        default: front.flatMap { apps[$0]?.shortcuts[chord] }?(self)
        }
    }

    private func focusNext() {
        let fields = items.keys.sorted().filter { items[$0]?.role == "AXTextField" }
        guard let focus, let index = fields.firstIndex(of: focus), index + 1 < fields.count else { return }
        self.focus = fields[index + 1]
        noteChange()
    }

    private func noteChange() {
        changed = .now
        onChange?(self)
    }
}

// MARK: - What the package sees of it

extension FakeMac: EventPosting {
    func post(_ event: InputEvent) {
        lock.withLock {
            events.append((event, .now))
            react(to: event)
        }
    }
}

extension FakeMac: AppOpening {
    func open(_ request: OpenRequest, through gate: InputGate) async throws -> HandsEffect {
        switch request {
        case let .app(name): return try await focus(name, through: gate)
        case let .link(url):
            try gate.check()
            lock.withLock { links.append(url) }
            return .notInSight
        case .folder: throw HandsFailure.system("no such folder")
        }
    }

    func focus(_ name: String, through gate: InputGate) async throws -> HandsEffect {
        guard lock.withLock({ apps[name] != nil }) else { throw HandsFailure.noSuchApp }
        try await Task.sleep(for: launchTime)
        try gate.check()
        lock.withLock {
            (front, focus, menu) = (name, nil, nil)
            changed = .now
        }
        return .done
    }
}

extension FakeMac: AccessDesktop {
    func frontApp() -> FrontApp? {
        lock.withLock {
            guard let app = front.flatMap({ apps[$0] }) else { return nil }
            let window = app.window.flatMap { items[$0] }
            return FrontApp(name: app.name, bundleID: app.bundleID, window: window?.title ?? "", frame: window?.frame)
        }
    }

    func frontWindow() -> MacNode? { node(lock.withLock { front.flatMap { apps[$0]?.window } }) }
    func openMenus() -> [MacNode] { [node(lock.withLock { menu })].compactMap { $0 } }
    func menuBar() -> MacNode? { node(lock.withLock { bar }) }
    func focusedNode() -> MacNode? { node(lock.withLock { isOwnPanelOpen ? nil : focus }) }
    func isKeyboardTaken() -> Bool { lock.withLock { isOwnPanelOpen } }
    func node(at point: CGPoint) -> MacNode? { node(lock.withLock { hit(point) }) }
    func screens() -> [CGRect] { [Self.screen.frame] }
    func label(of node: MacNode) -> MacNode? { self.node(lock.withLock { items[node.id]?.label }) }

    var isTypingProtected: Bool {
        lock.withLock { focus.flatMap { items[$0]?.subrole } == "AXSecureTextField" }
    }

    private func node(_ id: Int?) -> MacNode? { id.map { MacNode(mac: self, id: $0) } }

    fileprivate func pressThroughAccessibility(_ id: Int) throws {
        try lock.withLock {
            guard let item = items[id] else { throw AccessError.gone }
            guard item.act != nil || item.role == "AXCheckBox" else { throw AccessError.unsupported }
            activate(id)
        }
    }

    fileprivate func giveFocus(to id: Int) throws {
        try lock.withLock {
            guard ["AXTextField", "AXTextArea"].contains(items[id]?.role ?? "") else { throw AccessError.unsupported }
            (focus, isAllSelected) = (id, false)
        }
    }

    fileprivate func hasFocus(_ id: Int) -> Bool { lock.withLock { focus == id } }
}

struct MacNode: AccessNode {
    let mac: FakeMac
    let id: Int

    static func == (one: MacNode, other: MacNode) -> Bool { one.id == other.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    private func item() throws -> FakeMac.Item {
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
