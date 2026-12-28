// Which apps are built on Chromium comes from Freefall's SecureFieldMask.swift (MIT, see THIRD_PARTY.md).
import AppKit
import ApplicationServices
import WispHandsCore

/// The accessibility tree of web pages. Chromium only builds it once somebody asks: browsers when the role of the app is read,
/// Electron apps when `AXManualAccessibility` is set. That takes a moment the first time.
///
/// Electron apps then believe that a screen reader is there, and some say so: VS Code asks about it and changes its editor. So they
/// are only asked from the first step of a task on, and never for a question. The list that came with the question only has the frame of
/// their window, so there Claude begins by the picture, and Wisp already gets the names of what it clicks.
final class WebTree: @unchecked Sendable {
    static let shared = WebTree()

    /// How long the first read waits for the page.
    private static let firstBuild: Duration = .milliseconds(300)

    /// A process, and not the next one that gets its number.
    struct Process: Hashable {
        let pid: pid_t
        let launched: Date?

        init(_ app: NSRunningApplication) { (pid, launched) = (app.processIdentifier, app.launchDate) }
        init(pid: pid_t, launched: Date?) { (self.pid, self.launched) = (pid, launched) }
    }

    private let lock = NSLock()
    /// When each process was asked for its tree.
    private var asked: [Process: ContinuousClock.Instant] = [:]
    private var built: Set<Process> = []
    private var chromium: [Process: Bool] = [:]

    /// Asks the app to build the tree. Returns at once, and does nothing for apps without web pages.
    func wake(_ app: NSRunningApplication, isForTask: Bool = false) throws {
        guard let bundle = app.bundleURL, Self.showsPages(bundleID: app.bundleIdentifier, bundle: bundle) else { return }
        guard isForTask || Self.isBrowser(app.bundleIdentifier) else { return }
        let process = Process(app)
        let root = try MacDesktop.root(of: app)
        _ = try root.value(of: kAXRoleAttribute)
        guard lock.withLock({ asked[process] == nil }) else { return }
        do {
            // Never AXEnhancedUserInterface: it makes apps move their windows with an animation.
            try root.set("AXManualAccessibility", to: kCFBooleanTrue)
        } catch let error as AccessError where ![.busy, .gone, .notAllowed].contains(error) {
            // Browsers do not know it: being asked for the role is enough for them. Some Electron versions refuse it, but do it.
        }
        lock.withLock { asked[process] = .now }
    }

    /// Waits until the window shows its page, but only the first time and only briefly. Blocks the thread.
    func waitForPage(of app: NSRunningApplication, in window: AXHandle) throws {
        let process = Process(app)
        guard let start = lock.withLock({ built.contains(process) ? nil : asked[process] }) else { return }
        let end = max(start + Self.firstBuild, .now + .milliseconds(20))
        while try !Self.hasPage(window, until: end), ContinuousClock.now < end {
            Thread.sleep(forTimeInterval: 0.02)
        }
        _ = lock.withLock { built.insert(process) }
    }

    /// Built on Chromium without Electron's framework. Not tried in the real app.
    private static let others: Set<String> = ["com.microsoft.teams2"]

    /// The same for a running process, looked up once. One that macOS does not know yet is looked up again.
    func showsPages(_ pid: pid_t) -> Bool { NSRunningApplication(processIdentifier: pid).map(showsPages) ?? false }

    func showsPages(_ app: NSRunningApplication) -> Bool {
        guard let bundle = app.bundleURL else { return false }
        return showsPages(Process(app)) { Self.showsPages(bundleID: app.bundleIdentifier, bundle: bundle) }
    }

    func showsPages(_ process: Process, _ look: () -> Bool) -> Bool {
        if let known = lock.withLock({ chromium[process] }) { return known }
        let isOne = look()
        lock.withLock { chromium[process] = isOne }
        return isOne
    }

    /// Browsers by the beginning of their bundle id, which covers beta versions and web apps, and Electron by its framework.
    static func showsPages(bundleID: String?, bundle: URL) -> Bool {
        if isBrowser(bundleID) || bundleID.map(others.contains) == true { return true }
        let electron = bundle.appending(path: "Contents/Frameworks/Electron Framework.framework")
        return FileManager.default.fileExists(atPath: electron.path)
    }

    static func isBrowser(_ bundleID: String?) -> Bool {
        let browsers = [
            "com.google.Chrome", "org.chromium.Chromium", "com.microsoft.edgemac", "com.brave.Browser",
            "company.thebrowser.", "com.vivaldi.Vivaldi", "com.operasoftware.Opera", "ai.perplexity.comet",
        ]
        return bundleID.map { id in browsers.contains { id.hasPrefix($0) } } ?? false
    }

    /// Whether there is a page with content within the first nodes.
    static func hasPage<Node: AccessNode>(_ window: Node, until end: ContinuousClock.Instant, nodes: Int = 150) throws -> Bool {
        var queue = ArraySlice([window])
        var count = 0
        while let node = queue.popFirst(), count < nodes, ContinuousClock.now < end {
            count += 1
            do {
                let outline = try node.outline()
                if outline.role == "AXWebArea", !outline.children.isEmpty { return true }
                queue.append(contentsOf: outline.children)
            } catch let error as AccessError where error != .notAllowed {
                continue  // it is being built right now
            }
        }
        return false
    }

    /// The controls of a page that can be seen, in one trip. VoiceOver finds them the same way, in Safari and Chromium.
    static func controls(in page: AXHandle) throws -> [AXHandle] {
        let kinds = ["Button", "CheckBox", "Control", "Link", "RadioGroup", "TextField"]
        let search: [String: Any] = [
            "AXSearchKey": kinds.map { "AX\($0)SearchKey" }, "AXDirection": "AXDirectionNext",
            "AXResultsLimit": ListLimits.elements * 3 / 2, "AXVisibleOnly": true, "AXImmediateDescendantsOnly": false,
        ]
        var result: CFTypeRef?
        let error = AXUIElementCopyParameterizedAttributeValue(
            page.element, "AXUIElementsForSearchPredicate" as CFString, search as CFDictionary, &result
        )
        if error == .noValue || error == .parameterizedAttributeUnsupported { return [] }
        try AXHandle.check(error)
        return (result as? [AXUIElement] ?? []).map(AXHandle.init)
    }
}
