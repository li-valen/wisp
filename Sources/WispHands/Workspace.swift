import AppKit
import WispHandsCore

/// What `AppLauncher` needs from macOS, so that tests open nothing.
struct Workspace: Sendable {
    enum Item: Equatable, Sendable {
        case app(URL), folder(URL), link(URL)
        /// A document, in this very app.
        case document(URL, in: URL)
    }

    /// What an app shows in front: another page or folder is another title, tab or window.
    struct View: Equatable, Sendable {
        let window: AXHandle?
        let title: String
    }

    /// The process that has opened it.
    typealias Answer = @Sendable (Result<pid_t, any Error>) -> Void

    /// The second value says whether it may come to the front.
    typealias Open = @MainActor @Sendable (Item, Bool, @escaping Answer) -> Void

    let open: Open
    let frontApp: @MainActor @Sendable () -> pid_t?
    /// False for an app that lives in the menu bar only. Some change that after their launch.
    let comesToFront: @MainActor @Sendable (pid_t) -> Bool
    /// The app the keyboard goes to. That may be one from the menu bar.
    let keyboardApp: @Sendable () -> pid_t?
    /// The app that will open a page or folder, if it is running.
    let opener: @MainActor @Sendable (Item) -> pid_t?
    /// Nil while the app does not answer. Blocks until it does, so stay off the main thread.
    let view: @Sendable (pid_t) -> View?
    /// Whether the app has opened a window, on whichever desktop.
    let hasWindow: @Sendable (pid_t) -> Bool
    /// Whether an app has to be started for it, which can take some seconds.
    var hasToStart: @MainActor @Sendable (Item) -> Bool = { _ in false }
    /// Opens an app that is running once more, so that it comes to the front.
    var bring: @MainActor @Sendable (pid_t) -> Void = { _ in }
}

extension Workspace {
    private static let finder = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")

    static let live = Workspace(
        open: { open($0, activates: $1, $2) }, frontApp: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
        comesToFront: { NSRunningApplication(processIdentifier: $0)?.activationPolicy == .regular },
        keyboardApp: { MacDesktop.keyboardProcess() }, opener: { opener(of: $0) }, view: { view(of: $0) },
        hasWindow: { WindowOrder.hasWindow($0, in: WindowOrder.windows(.optionAll)) }, hasToStart: { hasToStart($0) }, bring: { bring($0) }
    )

    @MainActor
    private static func open(_ item: Item, activates: Bool, _ answer: @escaping Answer) {
        let configuration = NSWorkspace.OpenConfiguration()
        // The only way for an app that is not in front itself, as Wisp never is. Also right for one that is running.
        configuration.activates = activates
        let done: @Sendable (NSRunningApplication?, (any Error)?) -> Void = { app, error in
            answer(app.map { .success($0.processIdentifier) } ?? .failure(error ?? CocoaError(.fileNoSuchFile)))
        }
        switch item {
        case let .app(url):
            NSWorkspace.shared.openApplication(at: url, configuration: configuration, completionHandler: done)
        case let .link(url):
            NSWorkspace.shared.open(url, configuration: configuration, completionHandler: done)
        case let .folder(url):
            NSWorkspace.shared.open([url], withApplicationAt: finder, configuration: configuration, completionHandler: done)
        case let .document(url, app):
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration, completionHandler: done)
        }
    }

    @MainActor
    private static func opener(of item: Item) -> pid_t? {
        let app: URL?
        switch item {
        case .app: return nil
        case .folder: app = finder
        case let .link(url): app = NSWorkspace.shared.urlForApplication(toOpen: url)
        case let .document(_, own): app = own
        }
        guard let path = app?.resolvingSymlinksInPath().path else { return nil }
        return NSWorkspace.shared.runningApplications.first { $0.bundleURL?.resolvingSymlinksInPath().path == path }?
            .processIdentifier
    }

    @MainActor
    private static func hasToStart(_ item: Item) -> Bool {
        guard case let .app(url) = item else { return opener(of: item) == nil }
        let path = url.resolvingSymlinksInPath().path
        return !NSWorkspace.shared.runningApplications.contains { $0.bundleURL?.resolvingSymlinksInPath().path == path }
    }

    @MainActor
    private static func bring(_ pid: pid_t) {
        guard let url = NSRunningApplication(processIdentifier: pid)?.bundleURL else { return }
        open(.app(url), activates: true) { _ in }  // whether it came is looked at anyway
    }

    private static func view(of pid: pid_t) -> View? {
        do { return try MacDesktop.view(of: pid) } catch {
            return nil  // busy, as it often is while it opens something; it is asked again until the time is over
        }
    }
}
