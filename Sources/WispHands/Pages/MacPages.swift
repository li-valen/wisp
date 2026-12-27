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

    private let line: BrowserLine

    public init() { self.init(line: .live) }
    init(line: BrowserLine) { self.line = line }

    // MARK: - The text

    public func page(of owner: PageOwner) async throws -> OpenPage<AXHandle>? {
        guard let app = Self.process(of: owner) else { return nil }
        // Only browsers build their page for a question: other apps would take Wisp for a screen reader, and some say so.
        try WebTree.shared.wake(app)
        guard let found = try await Self.find(in: app) else { return nil }
        let isLoaded = try await Self.waitUntilLoaded(found.page)
        return OpenPage(
            element: found.page, app: app.localizedName ?? "the browser", bundleID: app.bundleIdentifier ?? "", process: app.processIdentifier,
            address: try Self.address(of: found.page), view: found.view, isLoaded: isLoaded
        )
    }

    /// Asks until the page is there: whoever is asked for the first time only begins to build it, also WebKit.
    private static func find(in app: NSRunningApplication) async throws -> PageFinder<AXHandle>.Found? {
        let isBrowser = BrowserKind(bundleID: app.bundleIdentifier ?? "") != nil, start = ContinuousClock.now
        var found: PageFinder<AXHandle>.Found?
        while true {
            let window = try MacDesktop.view(of: app.processIdentifier).window
            // One that stays empty is a page all the same, and Claude hears that it shows no text.
            let finder = PageFinder<AXHandle>(outline: { try $0.pageOutline() }, address: address)
            found = try window.flatMap { try finder.find(in: $0, until: start + build) } ?? found
            // Other apps can have pages, too, but one without any is not worth a long wait.
            let end = start + (isBrowser || found != nil ? build : search)
            guard !(found?.isBuilt ?? false), ContinuousClock.now < end else { return found }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private static func waitUntilLoaded(_ page: AXHandle) async throws -> Bool {
        let end = ContinuousClock.now + load
        // An app that does not say has loaded it.
        while try page.value(of: "AXLoaded") as? Bool == false {
            guard ContinuousClock.now < end else { return false }
            try await Task.sleep(for: .milliseconds(50))
        }
        return true
    }

    private static func address(of page: AXHandle) throws -> String { AXValues.text(try page.value(of: kAXURLAttribute)) ?? "" }

    private static func process(of owner: PageOwner) -> NSRunningApplication? {
        let front = MacDesktop.frontProcess()
        switch owner {
        case .front: return front
        case let .process(pid): return NSRunningApplication(processIdentifier: pid)
        case let .app(app):
            if front?.bundleIdentifier == app.bundleID { return front }
            return NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).first
        }
    }

    // MARK: - The code

    public func code(_ question: PageQuestion, of page: OpenPage<AXHandle>) async throws -> String {
        guard let kind = BrowserKind(bundleID: page.bundleID) else { throw PageTrouble.noScripts }
        let answer = try await line.answer(question.call(PageScript.source), from: page.process, kind)
        guard answer != PageScript.otherPage else { throw PageTrouble.otherPage }
        return answer
    }
}
