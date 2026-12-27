// Where open menus are found comes from Freefall's LiveSupport.swift, the focus inside a page from its SecureFieldMask.swift,
// and asking the app itself what is behind Wisp from its Executor.swift (MIT, see THIRD_PARTY.md).
import AppKit
import ApplicationServices
import Carbon.HIToolbox
import WispHandsCore

/// The real screen. Stay off the main thread: every call waits for another app. Needs the Accessibility permission and never
/// asks for it.
public struct MacDesktop: AccessDesktop {
    /// One call to the app in front. Shorter than for a single element: an app that hangs is found out with the first call.
    private static let appCall: Float = 0.1
    private static let callTime = Result { try AXHandle.limitCallTime() }

    public init() {}

    /// Lets Chrome begin with the accessibility tree of its page, which it only has once asked. Call it when the user begins to
    /// speak, so that the first look does not have to wait. Does not block.
    public static func prepare() {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let app = frontProcess() else { return }
            do { try WebTree.shared.wake(app) } catch {
                // The first look asks again, and says so if the app does not answer.
            }
        }
    }

    // MARK: - AccessDesktop

    public func frontApp() throws -> FrontApp? {
        guard let app = Self.frontProcess() else { return nil }
        let name = app.localizedName ?? ""
        let window: (title: String, frame: CGRect?)
        do { window = try Self.windowFacts(Self.root(of: app)) } catch is AccessError {
            window = ("", nil)  // the app is still worth naming
        }
        return FrontApp(name: name, bundleID: app.bundleIdentifier ?? "", window: window.title, frame: window.frame)
    }

    public func showPage() throws {
        if let app = Self.frontProcess() { try WebTree.shared.wake(app, isForTask: true) }
    }

    public func frontWindow() throws -> AXHandle? {
        guard let app = Self.frontProcess() else { return nil }
        try WebTree.shared.wake(app)
        let window = try Self.window(Self.root(of: app))
        if let window { try WebTree.shared.waitForPage(of: app, in: window) }
        return window
    }

    public func openMenus() throws -> [AXHandle] {
        guard let app = Self.frontProcess() else { return [] }
        let root = try Self.root(of: app)
        // Context menus hang from the app itself, next to its windows.
        let own = try (root.value(of: kAXChildrenAttribute) as? [AXUIElement] ?? []).prefix(32).map(AXHandle.init)
        let menus = try own.filter { try ["AXMenu", "AXPopover"].contains(Self.role($0)) }
        guard menus.isEmpty else { return menus }
        let bar = try root.handle(kAXMenuBarAttribute)
        let titles = try bar?.value(of: kAXSelectedChildrenAttribute) as? [AXUIElement] ?? []
        let pulledDown = try titles.flatMap { try AXHandle($0).outline().children }
        guard pulledDown.isEmpty else { return pulledDown }
        return try [Self.menuOverFocus(root)].compactMap { $0 }
    }

    public func menuBar() throws -> AXHandle? {
        guard let app = Self.frontProcess() else { return nil }
        return try Self.root(of: app).handle(kAXMenuBarAttribute)
    }

    public func defaultButton() throws -> AXHandle? {
        guard let app = Self.frontProcess() else { return nil }
        return try Self.window(Self.root(of: app))?.handle(kAXDefaultButtonAttribute)
    }

    public func isKeyboardTaken() throws -> Bool {
        _ = try Self.callTime.get()
        return try Self.appWithKeyboard()?.pid() == getpid()
    }

    public func windowOwners() -> WindowOwners? {
        let windows = WindowOrder.windows(), screens = screens(), own = getpid()
        guard !windows.isEmpty else { return nil }
        return WindowOwners { WindowOrder.apps(at: $0, in: windows, screens: screens, without: own).first }
    }

    /// Asks the app that really has the keyboard: a password panel can take it from the app in front.
    public func focusedNode() throws -> AXHandle? {
        _ = try Self.callTime.get()
        let app = try Self.appWithKeyboard()
        guard let app, try app.pid() != getpid() else { return nil }
        guard var focus = try app.handle(kAXFocusedUIElementAttribute) else { return nil }
        // Browsers may name the page. It knows more, and a page can hold another one.
        for _ in 0..<4 {
            guard try Self.role(focus) == "AXWebArea", let inner = try focus.handle(kAXFocusedUIElementAttribute),
                  inner != focus else { break }
            focus = inner
        }
        return focus
    }

    /// Never something of Wisp's: the companion sits right on the target and lets clicks through, so what is behind it counts.
    public func node(at point: CGPoint) throws -> AXHandle? {
        _ = try Self.callTime.get()
        do {
            let top = try Self.hit(point, in: AXHandle(AXUIElementCreateSystemWide()))
            guard let top, try top.pid() == getpid() else { return top }
        } catch AccessError.unsupported {
            // Freefall saw this wherever a window of its own took the clicks.
        }
        // An app that is asked itself looks past the windows of others, so ask the one whose window is on top there.
        for app in WindowOrder.apps(at: point, in: WindowOrder.windows(), screens: screens(), without: getpid()) {
            do {
                if let node = try Self.hit(point, in: Self.root(of: app)) { return node }
            } catch let error as AccessError where error != .notAllowed {
                continue  // it says nothing about its window, so the next one below is asked
            }
        }
        return try Self.frontProcess().flatMap { try Self.hit(point, in: Self.root(of: $0)) }
    }

    public var isTypingProtected: Bool { IsSecureEventInputEnabled() }

    public func screens() -> [CGRect] {
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(LineLimits.screens.upperBound))
        var count: UInt32 = 0
        // An error leaves the count at 0. The reader then lists the window without cutting it to the screens.
        CGGetActiveDisplayList(UInt32(ids.count), &ids, &count)
        return ids.prefix(Int(count)).map(CGDisplayBounds)
    }

    public func controls(in page: AXHandle) throws -> [AXHandle] { try WebTree.controls(in: page) }

    public func label(of node: AXHandle) throws -> AXHandle? { try node.handle(kAXTitleUIElementAttribute) }

    // MARK: - Pieces

    /// The app in front, unless it is Wisp.
    static func frontProcess() -> NSRunningApplication? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return nil }
        return app
    }

    /// The top of the app's tree, with the time limit for calls to the app itself.
    static func root(of app: NSRunningApplication) throws -> AXHandle {
        try root(of: app.processIdentifier)
    }

    static func root(of app: pid_t) throws -> AXHandle {
        _ = try callTime.get()
        let root = AXHandle.application(app)
        try AXHandle.check(AXUIElementSetMessagingTimeout(root.element, appCall))
        return root
    }

    private static func window(_ root: AXHandle) throws -> AXHandle? {
        if let window = try root.handle(kAXFocusedWindowAttribute) ?? root.handle(kAXMainWindowAttribute) { return window }
        return (try root.value(of: kAXWindowsAttribute) as? [AXUIElement])?.first.map(AXHandle.init)
    }

    private static func windowFacts(_ root: AXHandle) throws -> (title: String, frame: CGRect?) {
        guard let window = try window(root) else { return ("", nil) }
        let values = try window.values(of: [kAXTitleAttribute, kAXPositionAttribute, kAXSizeAttribute])
        let frame = AXValues.frame(position: values[1], size: values[2])
        let title = AXValues.text(values[0]) ?? ""
        // A sheet has no title of its own.
        guard title.isEmpty, let main = try root.handle(kAXMainWindowAttribute) else { return (title, frame) }
        return (AXValues.text(try main.value(of: kAXTitleAttribute)) ?? "", frame)
    }

    /// What an app shows in front, whether it is the app in front or not.
    static func view(of app: pid_t) throws -> Workspace.View {
        let root = try root(of: app)
        guard let window = try window(root) else { return Workspace.View(window: nil, title: "") }
        return Workspace.View(window: window, title: AXValues.text(try window.value(of: kAXTitleAttribute)) ?? "")
    }

    /// The app that gets the keys. Nil when it cannot be named.
    static func keyboardProcess() -> pid_t? {
        do {
            _ = try callTime.get()
            return try AXHandle(AXUIElementCreateSystemWide()).handle(kAXFocusedApplicationAttribute)?.pid()
        } catch {
            return nil  // asked again until the time is over
        }
    }

    private static func appWithKeyboard() throws -> AXHandle? {
        do {
            let system = AXHandle(AXUIElementCreateSystemWide())
            if let app = try system.handle(kAXFocusedApplicationAttribute) { return app }
        } catch let error as AccessError where error != .notAllowed {
            // Some apps cannot be named this way. The keyboard is then taken to be with the app in front.
        }
        return try frontProcess().map(root)
    }

    private static func role(_ handle: AXHandle) throws -> String {
        do { return AXValues.text(try handle.value(of: kAXRoleAttribute)) ?? "" } catch AccessError.gone { return "" }
    }

    private static func hit(_ point: CGPoint, in root: AXHandle) throws -> AXHandle? {
        var found: AXUIElement?
        let error = AXUIElementCopyElementAtPosition(root.element, Float(point.x), Float(point.y), &found)
        if error == .noValue { return nil }
        try AXHandle.check(error)
        return found.map(AXHandle.init)
    }

    /// Safari's menu of a `<select>` hangs from nothing, but lies over the button that has the focus or right below it.
    private static func menuOverFocus(_ root: AXHandle) throws -> AXHandle? {
        guard let button = try root.handle(kAXFocusedUIElementAttribute),
              try ["AXPopUpButton", "AXMenuButton", "AXComboBox"].contains(role(button)),
              let frame = try button.outline().frame else { return nil }
        for point in [CGPoint(x: frame.midX, y: frame.midY), CGPoint(x: frame.midX, y: frame.maxY + 8)] {
            var next = try hit(point, in: root)
            for _ in 0..<4 {
                guard let node = next else { break }
                if try role(node) == "AXMenu" { return node }
                next = try node.parent()
            }
        }
        return nil
    }
}

extension AXHandle {
    /// The process it belongs to.
    func pid() throws -> pid_t {
        var pid: pid_t = 0
        try Self.check(AXUIElementGetPid(element, &pid))
        return pid
    }
}
