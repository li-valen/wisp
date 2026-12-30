// That an app may answer with something that does not hold the place, mostly its menu bar, comes from Freefall's AX.swift (MIT, see
// THIRD_PARTY.md).
import AppKit
import ApplicationServices
import WispHandsCore

/// The app and window that a task works in, wherever the person is meanwhile.
extension MacDesktop {
    // MARK: - Where it is

    public func work(in app: FrontApp?, window: AXHandle?) {
        guard let app, let pid = app.pid else { return task.set(nil) }
        let process = NSRunningApplication(processIdentifier: pid)
        let name = FrontApp(name: process?.localizedName ?? app.name, bundleID: process?.bundleIdentifier ?? app.bundleID, pid: pid)
        let before = task.place.flatMap { $0.pid == pid ? $0 : nil }
        let place = TaskWindow.Place(app: name, process: process, window: nil, number: app.windowNumber)
        guard process != nil else { return task.set(place) }
        if let tab = task.takesOpened(in: pid) { return task.set(place.with(tab)) }
        // Its app only names windows that the person uses.
        if let before, before.tab != nil, app.windowNumber == nil || app.windowNumber == before.number { return }
        defer { goesByTabIfNeeded() }
        for _ in 0..<Self.tries {
            do { return task.set(try self.place(for: place, listed: window, before)) } catch AccessError.busy {
                Thread.sleep(forTimeInterval: Self.betweenTries)
            } catch { break }
        }
        // It does not answer. Its window is looked for once somebody asks for it. If no other one was named, the one from before stays.
        task.set(app.windowNumber == nil ? before ?? place : place)
    }

    /// A browser that loads a page does not answer for a moment.
    private static let tries = 4, betweenTries = 0.05

    private func place(for place: TaskWindow.Place, listed: AXHandle?, _ before: TaskWindow.Place?) throws -> TaskWindow.Place? {
        let root = try Self.root(of: place.pid)
        if let number = place.number {
            return TaskWindow.Place(app: place.app, process: place.process, window: try listed.map(Self.base) ?? Self.window(number, of: root), number: number)
        }
        guard let named = try root.handle(kAXFocusedWindowAttribute) else {
            // On another desktop an app names no window, and the one from before goes on working.
            return try before ?? place.with(Self.window(root).map(Self.base))
        }
        return named == before?.window ? before : place.with(try Self.base(of: named))
    }

    private static func window(_ number: Int, of root: AXHandle) throws -> AXHandle? {
        try windows(root).first { WindowCalls.number(of: $0.element) == number }
    }

    /// Asks the app only if it is in front: then the person may use another window of it.
    public func sight() throws -> Sight {
        if let place = task.place, let tab = place.tab {
            if let sight = sight(of: tab, place) { return sight }
        }
        guard let place = try found() else { return .inFront }
        return isFront(place) ? try look(at: place).sight : try whereabouts(of: place)
    }

    public func lastSight() throws -> Sight {
        guard let place = task.place, place.tab == nil, isFront(place), task.wasInFront(within: Self.moment) else { return try sight() }
        return .inFront
    }

    /// Covers the calls of one step, and no more.
    private static let moment: Duration = .milliseconds(100)

    /// Whoever has the browser in front has another tab or window of it there.
    public var isAppInFront: Bool { task.place.map { $0.tab == nil && isFront($0) } ?? true }

    func isFront(_ place: TaskWindow.Place) -> Bool { Self.frontProcess()?.processIdentifier == place.pid }

    /// The window of the task or the sheet on it, and how it can be reached. An app that is in front is asked once.
    private func look(at place: TaskWindow.Place) throws -> (window: AXHandle?, sight: Sight) {
        let found = try seen(place)
        task.notes(found.sight, of: place)
        return found
    }

    private func seen(_ place: TaskWindow.Place) throws -> (window: AXHandle?, sight: Sight) {
        let isFront = isFront(place)
        guard let window = place.window, !place.hasQuit else {
            // With a number it is a certain window, and the one in front may be another.
            return (nil, isFront && place.number == nil && !place.hasQuit ? .inFront : try whereabouts(of: place))
        }
        let focused = try Self.root(of: place.pid).handle(kAXFocusedWindowAttribute)
        if let focused, try focused == window || Self.base(of: focused) == window {
            return (focused, isFront ? .inFront : try whereabouts(of: place))
        }
        // An app in front that names no window at all.
        if focused == nil, isFront { return (window, .inFront) }
        let sight = try whereabouts(of: place)
        return sight == .closed ? (nil, sight) : (try sheet(on: window) ?? window, sight)
    }

    private func sheet(on window: AXHandle) throws -> AXHandle? {
        try window.outline().children.first { try Self.role($0) == "AXSheet" }
    }

    /// The place of the task. If its app has named no window so far, or did not answer, it is asked again.
    private func found() throws -> TaskWindow.Place? {
        guard let place = task.place, place.window == nil, place.tab == nil, !place.hasQuit else { return task.place }
        let root = try Self.root(of: place.pid)
        if let number = place.number {
            do { return try Self.window(number, of: root).map { task.found($0, for: place) } ?? place } catch AccessError.busy {
                return place  // the window server knows where it is, and the next one asks again
            }
        }
        guard let window = try Self.window(root) else { return place }
        return task.found(try Self.base(of: window), for: place)
    }

    /// For a window that is not the one in front.
    private func whereabouts(of place: TaskWindow.Place) throws -> Sight {
        guard let process = place.process, !place.hasQuit else { return .closed }
        if process.isHidden { return .hidden }
        guard let window = place.window else { return Self.sight(of: place) }
        do {
            if try window.value(of: kAXMinimizedAttribute) as? Bool == true { return .hidden }
        } catch AccessError.gone {
            return .closed
        } catch AccessError.busy {
            // The window server knows where it is all the same.
        }
        return place.number == nil ? .behind : Self.sight(of: place)
    }

    private static func sight(of place: TaskWindow.Place) -> Sight {
        WindowOrder.sight(of: place.number, onScreen: WindowOrder.windows(), all: { WindowOrder.windows(.optionAll) })
    }

    // MARK: - What is there

    /// Also once it has quit: then nobody else takes its place.
    func app(of task: TaskWindow.Place) throws -> FrontApp {
        if let tab = task.tab { return try app(of: tab, task) }
        let bare = { (place: TaskWindow.Place, sight: Sight) in
            FrontApp(name: place.app.name, bundleID: place.app.bundleID, pid: place.pid, windowNumber: place.number, sight: sight)
        }
        do {
            let place = try found() ?? task, (window, sight) = try look(at: place)
            guard let window else { return bare(place, sight) }
            do { return try Self.facts(bare(place, sight), window) } catch is AccessError { return bare(place, sight) }
        } catch let error as AccessError where error != .notAllowed {
            return bare(task, isFront(task) ? .inFront : Self.sight(of: task))  // it does not answer, and is still the app of the task
        }
    }

    /// The window of the task or the sheet on it, or without a task what the app in front names.
    func window(of app: NSRunningApplication) throws -> AXHandle? {
        guard task.place != nil else { return try Self.window(Self.root(of: app)) }
        return try found().flatMap { try look(at: $0).window }
    }

    /// Whether the person uses another window of the app that the task works in.
    func isTheirWindowOpen() throws -> Bool {
        guard let place = task.place, place.pid == Self.frontProcess()?.processIdentifier else { return false }
        return try lastSight() != .inFront
    }

    public func isInWorkplace(_ node: AXHandle) throws -> Bool {
        if let tab = task.place?.tab { return node.tabNode?.tab === tab }
        guard let window = try found()?.window else { return task.place == nil }
        if node == window { return true }
        if let number = task.place?.number, number == WindowCalls.number(of: node.element) { return true }
        // A sheet has a number of its own.
        guard let holder = try node.handle(kAXTopLevelUIElementAttribute) ?? node.handle(kAXWindowAttribute) else { return false }
        return try Self.base(of: holder) == window
    }

    /// Only the app of the task is asked: a window of the person's may lie over it, also one of the same app.
    func node(at point: CGPoint, in place: TaskWindow.Place) throws -> AXHandle? {
        do {
            guard !place.hasQuit, let node = try Self.hit(point, in: Self.root(of: place.pid)),
                  try node.outline().frame?.contains(point) == true, try isInWorkplace(node) else { return nil }
            return node
        } catch AccessError.unsupported {
            return nil  // it cannot say what lies in its window
        }
    }

    /// Whose focus counts. Nil when Wisp itself has the keyboard and there is no task.
    func appWithFocus() throws -> AXHandle? {
        guard let place = task.place else {
            guard let app = try Self.appWithKeyboard(), try app.pid() != getpid() else { return nil }
            return app
        }
        guard !place.hasQuit else { return nil }
        let own = try Self.root(of: place.pid)
        guard Self.frontProcess()?.processIdentifier == place.pid, let app = try Self.appWithKeyboard(),
              try app.pid() != getpid() else { return own }
        return app
    }

    // MARK: - Reaching it from behind

    public func eventTarget() throws -> ProcessTarget? {
        guard let place = try found(), !place.hasQuit else { return nil }
        let shown = WindowCalls.canAddress ? WindowOrder.windows().first { $0.number == place.number } : nil
        return ProcessTarget(pid: place.pid, window: shown?.number, corner: shown?.frame.origin ?? .zero, takesSingleLetters: pagesTakeClicks)
    }

    public var pagesTakeClicks: Bool { task.place?.process.map(WebTree.shared.showsPages) ?? false }

    /// Keys go to the window that the app names as its focused one, whatever they are addressed to. On another desktop it names none, and then
    /// what has the focus decides.
    public func hasKeys() throws -> Bool {
        if isInTab { return true }
        guard let place = try found(), let window = place.window, !place.hasQuit else { return false }
        let root = try Self.root(of: place.pid)
        if let focused = try root.handle(kAXFocusedWindowAttribute) { return try focused == window || Self.base(of: focused) == window }
        return try root.handle(kAXFocusedUIElementAttribute).map(isInWorkplace) ?? false
    }

    public func takeKeys() throws { if !isInTab { try task.place?.window?.set(kAXMainAttribute, to: kCFBooleanTrue) } }

    public func cancelButton() throws -> AXHandle? {
        guard let app = process(), !isInTab else { return nil }
        return try window(of: app)?.handle(kAXCancelButtonAttribute)
    }

    public func hasFilePanel() -> Bool {
        guard let place = task.place else { return false }
        return WindowOrder.hasFilePanel(over: place.pid, in: WindowOrder.windows()) {
            NSRunningApplication(processIdentifier: $0)?.bundleIdentifier == WindowOrder.filePanels
        }
    }

    public func coveredWindow() throws -> Int? {
        guard let place = task.place, place.tab == nil, !isFront(place), let number = place.number else { return nil }
        switch try whereabouts(of: place) {
        case .elsewhere: return number
        case .behind: return try isInTheOpen() ? nil : number
        case .inFront, .hidden, .closed: return nil
        }
    }

    public func isInTheOpen() throws -> Bool {
        guard let number = task.place?.number, !isInTab else { return false }
        let windows = WindowOrder.windows()
        return windows.contains { $0.number == number } && WindowOrder.covers(of: number, in: windows, without: getpid()).isEmpty
    }

    /// Chromium corrects everything once it is asked what is at a place.
    public func refresh() throws {
        if let tab = task.place?.tab { return tab.forget() }
        guard let place = task.place, pagesTakeClicks, let window = place.window else { return }
        let values = try window.values(of: [kAXPositionAttribute, kAXSizeAttribute])
        guard let frame = AXValues.frame(position: values[0], size: values[1]) else { return }
        _ = try Self.hit(CGPoint(x: frame.midX, y: frame.midY), in: Self.root(of: place.pid))
    }

    // MARK: - The person

    public func personsApp() -> FrontApp? {
        Self.frontProcess().map { app in
            FrontApp(name: app.localizedName ?? "", bundleID: app.bundleIdentifier ?? "", pid: app.processIdentifier, since: task.came(app.processIdentifier))
        }
    }

    public func namedWindow() throws -> Int? {
        guard let place = task.place, place.tab == nil, !place.hasQuit else { return nil }
        return try Self.root(of: place.pid).handle(kAXFocusedWindowAttribute).flatMap { WindowCalls.number(of: try Self.base(of: $0).element) }
    }

    public func lastVisit() -> ContinuousClock.Instant? {
        guard let place = task.place else { return nil }
        return Self.frontProcess()?.processIdentifier == place.pid ? .now : task.left
    }

    public func lastTyping() -> ContinuousClock.Instant? { task.typed }
    public func forgetTyping() { task.forgetTyping() }

    // MARK: - Pieces

    static func named(_ app: NSRunningApplication) -> FrontApp {
        FrontApp(name: app.localizedName ?? "", bundleID: app.bundleIdentifier ?? "", pid: app.processIdentifier)
    }

    /// `window` may be a sheet, which has no title of its own and is not what the number is about.
    static func facts(_ app: FrontApp, _ window: AXHandle) throws -> FrontApp {
        let values = try window.values(of: [
            kAXTitleAttribute, kAXPositionAttribute, kAXSizeAttribute, kAXRoleAttribute, kAXParentAttribute,
        ])
        let holder = AXValues.text(values[3]) == "AXSheet" ? AXHandle.element(values[4]) : nil
        let own = AXValues.text(values[0]) ?? ""
        let title = try own.isEmpty ? holder.map { AXValues.text(try $0.value(of: kAXTitleAttribute)) ?? "" } ?? own : own
        return FrontApp(
            name: app.name, bundleID: app.bundleID, window: title, frame: AXValues.frame(position: values[1], size: values[2]), pid: app.pid,
            windowNumber: app.windowNumber ?? WindowCalls.number(of: (holder ?? window).element), sight: app.sight
        )
    }

    /// The window that a sheet hangs on, or the window itself.
    static func base(of window: AXHandle) throws -> AXHandle {
        var window = window
        for _ in 0..<4 {
            guard try role(window) == "AXSheet", let parent = try window.parent() else { break }
            window = parent
        }
        return window
    }
}
