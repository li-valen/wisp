import Foundation
import WispHandsCore

/// The page that Wisp has opened behind their window while Claude was still thinking, so that the step which wants it only has to bring it up.
final class ReadyPage: @unchecked Sendable {  // everything is guarded by `lock`
    struct Page {
        let url: URL
        /// Who has it.
        let app: pid_t
        /// What that app showed before.
        let before: Workspace.View?
        let since = ContinuousClock.now
    }

    /// Later than this nobody knows what became of it.
    static let life: Duration = .seconds(60)

    private let lock = NSLock()
    private var page: Page?

    /// False if it is there already.
    func begins(_ page: Page) -> Bool {
        lock.withLock {
            if let old = self.page, old.url == page.url, old.since.duration(to: .now) < Self.life { return false }
            self.page = page
            return true
        }
    }

    /// macOS could not open it.
    func failed(_ url: URL) { lock.withLock { if page?.url == url { page = nil } } }

    /// Once. The next time it is opened as ever.
    func take(_ url: URL) -> Page? {
        lock.withLock {
            guard let page, page.url == url else { return nil }
            self.page = nil
            return page.since.duration(to: .now) < Self.life ? page : nil
        }
    }
}

extension AppLauncher {
    /// Opens a web page without bringing it to the front, and tells nobody whether it worked: whoever wants it opens it with a step.
    /// - Parameter mayBeSeen: Whether it may go into the very window that they are looking at. macOS puts it there if the browser is in front.
    func openAhead(_ address: String, mayBeSeen: Bool) async {
        // One that has to start could come to the front by itself.
        guard let url = Self.link(address), await !workspace.hasToStart(.link(url)), let app = await workspace.opener(.link(url)) else { return }
        let isInFront = await workspace.frontApp() == app
        guard mayBeSeen || !isInFront, ready.begins(ReadyPage.Page(url: url, app: app, before: workspace.view(app))) else { return }
        await workspace.open(.link(url), false) { [ready] answer in
            if case .failure = answer { ready.failed(url) }
        }
    }

    private static func link(_ address: String) -> URL? {
        guard case let .link(url)? = try? OpenRequest.reading(address) else { return nil }  // nothing that may be opened
        return url
    }

    /// Brings up what was opened ahead. Nil if there is no such page, or if they have used that browser since: then nobody knows what it shows.
    func showReady(_ item: Workspace.Item, isAwaited: @Sendable () -> Bool, through gate: InputGate) async throws -> HandsEffect? {
        guard case let .link(url) = item, let page = ready.take(url) else { return nil }
        guard await workspace.frontApp() != page.app else { return isAwaited() && sinceInput() >= page.since.duration(to: .now) ? .opened(page.app) : nil }
        if isAwaited() { await workspace.bring(page.app) }
        for _ in 0..<Self.looksAtPage {
            try gate.check()
            let isInFront = await workspace.frontApp() == page.app
            if isInFront || !isAwaited(), workspace.view(page.app) != page.before { break }
            try await sleep(Self.lookAtPage)
        }
        return .opened(page.app)
    }
}
