import Foundation
import WispHandsCore
@testable import WispHands

/// How links get to a browser of a `FakeMac`: the real launcher, and macOS made up. A page opens in the window that has the keys of the browser.
extension FakeMac {
    /// - Parameter onLink: Gets the window that the page is in.
    func launcher(for browser: String, onLink: @escaping @Sendable (FakeMac, MacNode) -> Void) -> AppLauncher {
        let pid = lock.withLock { apps[browser]?.pid } ?? 0
        let open: Workspace.Open = { [self] item, activates, reply in
            lock.withLock {
                if case let .link(url) = item { links.append(url) }
                if activates { switchTo(browser) }
                if let window = apps[browser]?.window { onLink(self, MacNode(mac: self, id: window)) }
            }
            reply(.success(pid))
        }
        let view: @Sendable (pid_t) -> Workspace.View? = { [self] _ in
            Workspace.View(window: nil, title: lock.withLock { apps[browser]?.window.flatMap { items[$0]?.title } } ?? "")
        }
        let front = { @Sendable [self] in lock.withLock { front.flatMap { apps[$0]?.pid } } }
        let workspace = Workspace(
            open: open, frontApp: front, comesToFront: { _ in true }, keyboardApp: front, opener: { _ in pid }, view: view, hasWindow: { _ in true }
        )
        return AppLauncher(
            finder: AppFinder(directories: [], running: { [] }), workspace: workspace, sinceInput: person.sinceInput,
            beside: OwnWindow(mac: lender, windows: windows, opens: open, view: view)
        )
    }

    private var windows: AppWindows {
        AppWindows(
            named: { [self] pid in lock.withLock { app(pid)?.window.map { AppWindows.Named(number: $0) } } },
            shown: { [self] pid in lock.withLock { Set(app(pid)?.windows ?? []).intersection(order) } },
            bringUp: { [self] _, window in lock.withLock { bringUp(window) } }, isKeyboardTaken: { [self] in lock.withLock { isOwnPanelOpen } }
        )
    }

    private func app(_ pid: pid_t) -> App? { apps.values.first { $0.pid == pid } }
}
