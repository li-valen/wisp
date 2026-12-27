import CoreGraphics
import Foundation
import WispHandsCore
@testable import WispHands

/// A made-up Mac for whole tasks: apps with windows that react to what is posted, as real ones do. The real reader, hands,
/// settler, gate and loop work on it. Everything runs under one lock that `act` and `onChange` may take again.
/// Here are the windows and what is in them, in FakeMac+Apps the apps and the person, in FakeMac+Desktop what the package sees.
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

    /// Somebody read the text of a password field.
    struct ReadPassword: Error {}

    static let screen = ScreenFrame(
        number: 1, pixelWidth: 1600, pixelHeight: 1000, frame: CGRect(x: 0, y: 0, width: 1600, height: 1000)
    )

    let lock = NSRecursiveLock()
    fileprivate(set) var items: [Int: Item] = [:]
    var apps: [String: App] = [:]
    /// The app in front.
    var front: String?
    /// The windows on the screen, from front to back.
    var order: [Int] = []
    /// The field in which all of the text is selected.
    var selected: Int?
    var menu: Int?
    /// A window of another app that stays on top of everything.
    var floating: Int?
    var bar: Int?
    /// The app whose shortcut is being carried out.
    var acting: String?
    var pressed: (item: Int?, at: CGPoint)?
    var events: [(event: InputEvent, time: ContinuousClock.Instant)] = []
    /// When something last changed, in each app by its name, and "" for what the whole screen shows.
    var changes: [String: ContinuousClock.Instant] = [:]
    /// The app and window that the task works in.
    var place: (app: App, window: Int?)?
    /// The app that the settler listens to.
    var heard: String?
    /// Windows on another desktop, and minimized ones.
    var away: Set<Int> = [], minimized: Set<Int> = []
    var touches = Touches()
    /// The apps that were asked to show their page, by name.
    var shownPages: [String] = []
    /// The apps that Wisp has put in front again, by name.
    var gaveBack: [String] = []
    var links: [URL] = []
    var drops: [String] = []
    /// Whether a window of Wisp's own has the keyboard, as its panel does.
    var isOwnPanelOpen = false
    /// Runs after every change of a text or a control.
    var onChange: Action?
    /// How often an app was asked for something through accessibility.
    var trips = 0

    /// How long an app takes to open.
    let launchTime: Duration

    init(launchTime: Duration = .milliseconds(30)) {
        self.launchTime = launchTime
    }

    // MARK: - Setting it up

    @discardableResult
    func add(
        _ role: String, _ title: String = "", at frame: CGRect?, in parent: MacNode? = nil,
        _ change: (inout Item) -> Void = { _ in }
    ) -> MacNode {
        lock.withLock {
            let id = (items.keys.max() ?? 0) + 1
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
            noteChange(of: node.id)
        }
    }

    /// With everything in it.
    func remove(_ id: Int) {
        lock.withLock {
            items[id]?.children.forEach(remove)
            if let parent = items[id]?.parent { items[parent]?.children.removeAll { $0 == id } }
            items[id] = nil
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
            changes[""] = .now
        }
    }

    func closeMenu() {
        lock.withLock {
            menu = nil
            changes[""] = .now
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

    // MARK: - Looking at it

    var posted: [InputEvent] { lock.withLock { events.map(\.event) } }
    var firstPost: ContinuousClock.Instant? { lock.withLock { events.first?.time } }
    var openedLinks: [URL] { lock.withLock { links } }
    /// What was let go of somewhere else than where it was picked up.
    var dropped: [String] { lock.withLock { drops } }

    func value(_ node: MacNode) -> String { lock.withLock { items[node.id]?.value ?? "" } }
    func item(_ node: MacNode) -> Item? { lock.withLock { items[node.id] } }
    func forgetEvents() { lock.withLock { events = [] } }

    /// The window, menu or menu bar that holds it.
    func root(of id: Int) -> Int {
        lock.withLock {
            var root = id
            while let parent = items[root]?.parent { root = parent }
            return root
        }
    }

    // MARK: - Reacting to the mouse and keyboard

    /// To what the real ones do: a click goes to what is on top there, a key to the app in front.
    func react(to event: InputEvent) {
        switch event {
        case let .buttonDown(.left, place, _): pressed = (hit(place), place)
        case let .buttonUp(.left, place, _):
            defer { pressed = nil }
            guard let pressed, let item = pressed.item else { return }
            if pressed.at == place, hit(place) == item { return click(item) }
            if pressed.at != place { drops.append(items[item]?.title ?? "") }
        case let .text(text): if let front { insert(text, in: front) }
        case let .keyDown(chord): if let front { press(chord, in: front) }
        case .buttonDown, .buttonUp, .move, .drag, .keyUp, .scroll: break
        }
    }

    /// The control or text at that place, in the window that is on top there. What was added last lies on top.
    func hit(_ place: CGPoint) -> Int? {
        for root in [menu, floating].compactMap({ $0 }) + order {
            if let found = hit(place, in: root) { return found }
        }
        return nil
    }

    func hit(_ place: CGPoint, in id: Int) -> Int? {
        guard let item = items[id], item.frame?.contains(place) ?? true else { return nil }
        for child in item.children.reversed() {
            if let found = hit(place, in: child) { return found }
        }
        return item.frame == nil ? nil : id
    }

    /// The first click on a window behind brings it to the front, as macOS does.
    private func click(_ id: Int) {
        bringUp(root(of: id))
        var next: Int? = id
        while let id = next, let item = items[id] {
            if ["AXTextField", "AXTextArea"].contains(item.role) {
                setFocus(to: id)
                return react(to: id)
            }
            if item.act != nil || ["AXRow", "AXCheckBox"].contains(item.role) { return activate(id) }
            next = item.parent
        }
    }

    /// What a control does when it is clicked or pressed.
    func activate(_ id: Int) {
        guard let item = items[id], item.isEnabled else { return }
        if item.role == "AXCheckBox" { items[id]?.value = item.value == "1" ? "0" : "1" }
        if item.role == "AXRow" { items[id]?.isSelected = true }
        item.act?(self)
        react(to: id)
    }

    /// Letters go to what has the focus in the window that the app names as its focused one.
    func insert(_ text: String, in app: String) {
        guard let focus = focus(of: app) else { return }
        let before = selected == focus ? "" : items[focus]?.value ?? ""
        items[focus]?.value = before + text
        selected = nil
        react(to: focus)
    }

    func press(_ chord: KeyChord, in app: String) {
        let focus = focus(of: app)
        let isArea = focus.flatMap { items[$0]?.role } == "AXTextArea"
        switch chord {
        case KeyChord(.character("a"), .command): selected = focus
        case KeyChord(.named(.enter)) where isArea: insert("\n", in: app)
        case KeyChord(.named(.tab)) where !isArea: focusNext(in: app)
        case KeyChord(.named(.delete)) where focus != nil && selected == focus: insert("", in: app)
        default:
            acting = app
            defer { acting = nil }
            apps[app]?.shortcuts[chord]?(self)
        }
    }

    private func focusNext(in app: String) {
        guard let focus = focus(of: app) else { return }
        let window = root(of: focus)
        let fields = items.keys.sorted().filter { items[$0]?.role == "AXTextField" && root(of: $0) == window }
        guard let index = fields.firstIndex(of: focus), index + 1 < fields.count else { return }
        setFocus(to: fields[index + 1])
        react(to: focus)
    }

    /// The settler hears of it, if it listens to that app.
    func noteChange(of id: Int) { changes[owner(of: root(of: id)) ?? ""] = .now }

    private func react(to id: Int) {
        noteChange(of: id)
        onChange?(self)
    }
}
