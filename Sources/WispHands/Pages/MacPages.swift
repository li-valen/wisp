import AppKit
import ApplicationServices
import WispHandsCore

/// The pages of the browsers on this Mac: their text through accessibility, their code by asking the browser. Changes nothing in them, brings
/// nothing to the front, and needs no more permission than the hands until somebody asks about code.
public struct MacPages: PageBrowser {
    /// Browsers build the tree of a page when somebody asks for it. That took Chromium 50 to 115 ms.
    private static let build: Duration = .milliseconds(300)
    /// For an app that is no browser.
    private static let search: Duration = .milliseconds(100)
    /// For a page that says that it is still loading.
    private static let load: Duration = .seconds(1)
    /// Some pages change their title to and fro, "Messenger" and "Anna messaged you". So another title only counts if it stays.
    private static let blink: Duration = .milliseconds(1_200)

    private let line: BrowserLine

    public init() { self.init(line: .live) }
    init(line: BrowserLine) { self.line = line }

    // MARK: - The text

    public func page(of owner: PageOwner, until end: ContinuousClock.Instant) async throws -> OpenPage<AXHandle>? {
        var isOther = false
        // Two copies of a browser can run at the same time. The one with the window that Claude saw is meant.
        for app in Self.processes(of: owner) {
            do {
                if let page = try await page(in: app, of: owner, until: end) { return page }
            } catch is OtherPageInFront { isOther = true }
        }
        if isOther { throw OtherPageInFront() }
        return nil
    }

    private func page(in app: NSRunningApplication, of owner: PageOwner, until end: ContinuousClock.Instant) async throws -> OpenPage<AXHandle>? {
        // Only browsers build their page for a question: other apps would take Wisp for a screen reader, and some say so.
        try WebTree.shared.wake(app)
        guard let found = try await Self.find(in: app, of: owner, until: end) else { return nil }
        let isLoaded = try await Self.waitUntilLoaded(found.page, until: end)
        return OpenPage(
            element: found.page, app: app.localizedName ?? "the browser", bundleID: app.bundleIdentifier ?? "", process: app.processIdentifier,
            address: try Self.address(of: found.page), view: found.view, isLoaded: isLoaded
        )
    }

    /// Asks until the page is there: whoever is asked for the first time only begins to build it, also WebKit.
    private static func find(
        in app: NSRunningApplication, of owner: PageOwner, until limit: ContinuousClock.Instant
    ) async throws -> PageFinder<AXHandle>.Found? {
        let isBrowser = BrowserKind(bundleID: app.bundleIdentifier ?? "") != nil, begun = ContinuousClock.now
        var found: PageFinder<AXHandle>.Found?, start = begun
        while true {
            let view = try view(of: app.processIdentifier, owner)
            guard owner.isStill(inWindow: view.title) else {
                guard ContinuousClock.now < min(begun + blink, limit) else { throw OtherPageInFront() }
                try await Task.sleep(for: .milliseconds(100))
                start = .now
                continue
            }
            // One that stays empty is a page all the same, and Claude hears that it shows no text.
            let finder = PageFinder<AXHandle>(outline: { try $0.pageOutline() }, address: address)
            found = try view.window.flatMap { try finder.find(in: $0, until: start + build) } ?? found
            // Other apps can have pages, too, but one without any is not worth a long wait.
            let end = min(start + (isBrowser || found != nil ? build : search), limit)
            guard !(found?.isBuilt ?? false), ContinuousClock.now < end else { return found }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// The window that Claude saw, also if the person uses another one of the same app by now. One on another desktop is not named any more.
    private static func view(of app: pid_t, _ owner: PageOwner) throws -> Workspace.View {
        guard case let .app(seen) = owner, let number = seen.windowNumber,
              let window = try MacDesktop.windows(MacDesktop.root(of: app)).first(where: { WindowCalls.number(of: $0.element) == number }) else {
            return try MacDesktop.view(of: app)
        }
        return Workspace.View(window: window, title: AXValues.text(try window.value(of: kAXTitleAttribute)) ?? "")
    }

    private static func waitUntilLoaded(_ page: AXHandle, until limit: ContinuousClock.Instant) async throws -> Bool {
        let end = min(ContinuousClock.now + load, limit)
        // An app that does not say has loaded it.
        while try page.value(of: "AXLoaded") as? Bool == false {
            guard ContinuousClock.now < end else { return false }
            try await Task.sleep(for: .milliseconds(50))
        }
        return true
    }

    private static func address(of page: AXHandle) throws -> String { AXValues.text(try page.value(of: kAXURLAttribute)) ?? "" }

    private static func processes(of owner: PageOwner) -> [NSRunningApplication] {
        let front = MacDesktop.frontProcess()
        switch owner {
        case .front: return [front].compactMap { $0 }
        case let .process(pid): return [NSRunningApplication(processIdentifier: pid)].compactMap { $0 }
        case let .app(app):
            if let pid = app.pid { return [NSRunningApplication(processIdentifier: pid)].compactMap { $0 } }
            let all = NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID)
            return all.filter { $0 == front } + all.filter { $0 != front }
        }
    }

    // MARK: - One link

    public func link(at place: CGPoint, of page: OpenPage<AXHandle>) throws -> PageNode? {
        let deepest = 6
        var next = try MacDesktop.hit(place, in: MacDesktop.root(of: page.process))
        for _ in 0..<deepest {
            guard let handle = next else { return nil }
            let node = try handle.facts().node
            if node.role == "AXLink" { return node }
            next = try handle.parent()
        }
        return nil
    }

    // MARK: - The code

    public func code(_ question: PageQuestion, of page: OpenPage<AXHandle>, mayAsk: Bool) async throws -> String {
        guard let kind = BrowserKind(bundleID: page.bundleID) else { throw PageTrouble.noScripts }
        let answer = try await line.answer(question.call(PageScript.source), from: page.process, kind, mayAsk: mayAsk)
        guard answer != PageScript.otherPage else { throw PageTrouble.otherPage }
        return answer
    }
}
