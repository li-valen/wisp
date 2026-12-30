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
        var letter: String?, modifiers = KeyModifiers.command
        /// Of an item: whether the app itself does something about it, and not only its windows.
        var isForApp = false
        /// What it does besides being pressed.
        var offers: [AccessAction: Action] = [:]
        /// Of a link.
        var address: String?
        /// The text next to it that says what it is for.
        var label: Int?
        /// Whether it says yes to everything, and letters that are sent to its app vanish.
        var isDeaf = false
        /// Whether it ignores a click that a script has made.
        var wantsRealClick = false
        /// Whether it only takes the focus from a real click.
        var wantsClick = false
        /// Of a window or a sheet: what Return and Esc press.
        var defaultButton: Int?, cancelButton: Int?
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
    var items: [Int: Item] = [:]
    var apps: [String: App] = [:]
    /// The app in front, and since when. Nil if it was there from the beginning.
    var front: String?, frontSince: ContinuousClock.Instant?
    /// The windows on the screen, from front to back.
    var order: [Int] = []
    /// The app of a panel that has the keyboard over the app in front, as a terminal can have one.
    var panelWithKeys: String?
    /// Whether it does not say whose window is where.
    var isWindowServerDeaf = false
    /// The field in which all of the text is selected.
    var selected: Int?
    /// The letters that a pop-up of a page has got last.
    var ahead: (button: Int, letters: String, at: ContinuousClock.Instant)?
    var menu: Int?
    /// A window of another app that stays on top of everything.
    var floating: Int?
    var bar: Int?
    /// The app whose shortcut is being carried out.
    var acting: String?
    var pressed: (item: Int?, at: CGPoint)?
    var events: [(event: InputEvent, target: EventTarget, time: ContinuousClock.Instant)] = []
    /// When something last changed, in each app by its name, and "" for what the whole screen shows.
    var changes: [String: ContinuousClock.Instant] = [:]
    /// The app and window that the task works in.
    var place: (app: App, window: Int?)? {
        get { Workplace.isLeftOut ? nil : workplaces[Self.hands] }
        set { workplaces[Self.hands] = newValue }
    }
    /// Each hands have one of their own. Those of the task come first.
    private var workplaces: [Int: (app: App, window: Int?)] = [:]
    @TaskLocal static var hands = 0
    /// The app that the settler listens to.
    var heard: String?
    /// Windows on another desktop, and minimized ones.
    var away: Set<Int> = [], minimized: Set<Int> = []
    var touches = Touches()
    /// Whether an Open or Save panel lies over the window of the task.
    var isFilePanelOpen = false
    /// The windows that are kept awake, and whether macOS allows that.
    var awake: Set<Int> = [], letsWake = true
    /// How often an input method would have been switched off, for the whole Mac.
    var inputMethodPauses = 0
    /// How often an app behind was asked to say again what is in its page.
    var refreshes = 0
    /// How far each app has scrolled, by name.
    var scrolled: [String: Double] = [:]
    /// The apps that were asked to show their page, by name.
    var shownPages: [String] = []
    /// The apps that Wisp has put in front again, by name.
    var gaveBack: [String] = []
    /// The person's pointer.
    var pointer = CGPoint(x: 1500, y: 950)
    /// Gets their keys and clicks while Wisp holds them back.
    var holding: KeyHold.Keeps?
    /// The app that Wisp has in front for a moment.
    var lent: String?
    /// What was borrowed and given back, in order.
    var loans: [String] = []
    /// Whether a menu of another app is open, and whether macOS lets Wisp hold back keys.
    var isMenuOpen = false, letsHold = true
    /// Runs whenever the open menus are asked for, which each list does once.
    var onList: Action?
    /// Whether a pop-up button answers a press only once its menu is closed, as real ones do.
    var menuPressesHang = true
    /// Runs when a menu has just opened.
    var onMenu: Action?
    /// Whether its browsers run scripts for others, and what stands in the way. Nil in a Mac without any.
    var scripts: PageScripts?
    /// How often something was copied.
    var copies = 0
    /// Runs when the window of the task has just come to the front for a step.
    var onLoan: Action?
    var links: [URL] = []
    var drops: [String] = []
    /// Whether a window of Wisp's own has the keyboard, as its panel does.
    var isOwnPanelOpen = false
    /// Runs after every change of a text or a control.
    var onChange: Action?
    /// How often an app was asked for something through accessibility, and when it has said last that the window of the task is in front.
    var trips = 0, seenInFrontAt: ContinuousClock.Instant?

    var quirks = Quirks()
    /// What a test has seen in front at the end.
    var seenAtLast: String?

    /// How long an app takes to open.
    var launchTime: Duration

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
    func openMenu(
        at place: CGPoint, _ choices: [String], hangingFrom button: MacNode? = nil, chosen: @escaping @Sendable (FakeMac, String) -> Void
    ) {
        lock.withLock {
            let frame = CGRect(x: place.x, y: place.y, width: 200, height: Double(choices.count) * 24)
            let menu = add("AXMenu", at: frame, in: button)
            for (index, choice) in choices.enumerated() {
                let row = CGRect(x: place.x, y: place.y + Double(index) * 24, width: 200, height: 24)
                add("AXMenuItem", choice, at: row, in: menu) { $0.act = { chosen($0, choice); $0.closeMenu() } }
            }
            self.menu = menu.id
            changes[""] = .now
            onMenu?(self)
        }
    }

    /// What hangs from a pop-up button goes with it.
    func closeMenu() {
        lock.withLock {
            if let menu, items[menu]?.parent != nil { remove(menu) }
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
    /// What moved the person's pointer or went through their keyboard.
    var postedToScreen: [InputEvent] { lock.withLock { events.filter { $0.target == .screen }.map(\.event) } }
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
        case let .move(place), let .buttonDown(_, place, _), let .buttonUp(_, place, _), let .drag(_, place): pointer = place
        case .keyDown, .keyUp, .text, .scroll: break
        }
        switch event {
        case let .buttonDown(.left, place, _): pressed = (hit(place), place)
        case let .buttonUp(.left, place, _):
            defer { pressed = nil }
            guard let pressed, let item = pressed.item else { return }
            if pressed.at == place, hit(place) == item {
                bringUp(root(of: item))
                return click(item)
            }
            if pressed.at != place { drops.append(items[item]?.title ?? "") }
        case let .text(text): if let front { insert(text, in: front) }
        case let .keyDown(chord): if let front { press(chord, in: front) }
        case let .scroll(down, _, _): if let front { scrolled[front, default: 0] += down }
        case .buttonDown, .buttonUp, .move, .drag, .keyUp: break
        }
    }

    /// To what is sent to one app: it goes to the window with its keys, whatever is in front. Only pages of Chromium take a click.
    func react(to event: InputEvent, sentTo target: ProcessTarget) {
        guard let app = apps.values.first(where: { $0.pid == target.pid }) else { return }
        switch event {
        case let .text(text):
            if let focus = focus(of: app.name), items[focus]?.isDeaf == true { return }
            insert(text, in: app.name)
        case let .keyDown(chord): press(chord, in: app.name)
        case let .buttonDown(.left, place, _):
            guard app.isChromium, let window = target.window, let item = hit(place, in: window) else { return }
            apps[app.name]?.window = window
            click(item)
        case let .scroll(down, _, _):
            guard let window = target.window, !app.isChromium || awake.contains(window) || isInTheOpen() else { return }
            scrolled[app.name, default: 0] += down
        case .buttonDown, .buttonUp, .move, .drag, .keyUp: break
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

    private func click(_ id: Int) {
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
        if items[focus]?.role == "AXPopUpButton" { return typeAhead(text, in: focus) }
        let before = selected == focus ? "" : items[focus]?.value ?? ""
        items[focus]?.value = before + text
        selected = nil
        react(to: focus)
    }

    /// In an app that is not active, shortcuts answer nothing and do nothing, and a sheet takes no Return.
    func press(_ chord: KeyChord, in app: String) {
        let focus = focus(of: app)
        let isArea = focus.flatMap { items[$0]?.role } == "AXTextArea", isActive = app == front
        let isShortcut = !chord.modifiers.isDisjoint(with: [.command, .control])
        if isActive, menu != nil, chord == KeyChord(.named(.escape)) { return closeMenu() }
        if !isActive, isShortcut || chord == KeyChord(.named(.enter)) && apps[app]?.window.flatMap(sheet) != nil && !isArea { return }
        switch chord {
        case KeyChord(.character("a"), .command): selected = focus
        case KeyChord(.character("c"), .command): copies += 1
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

    func react(to id: Int) {
        noteChange(of: id)
        onChange?(self)
    }
}
