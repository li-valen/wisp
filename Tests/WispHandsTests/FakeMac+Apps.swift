import CoreGraphics
import Foundation
import WispHandsCore
@testable import WispHands

/// The apps of a `FakeMac`, their windows, and who has the focus in them.
extension FakeMac {
    struct App {
        let name: String
        let bundleID: String
        let pid: Int32
        /// The window that gets its keys. Nil when it names none.
        var window: Int?
        /// What has the focus in each of its windows.
        var focus: [Int: Int] = [:]
        var windows: [Int] = []
        var shortcuts: [KeyChord: Action] = [:]
    }

    static let windowFrame = CGRect(x: 0, y: 0, width: 1200, height: 900)

    // MARK: - Setting it up

    /// Adds an app with a window. The first one is in front.
    @discardableResult
    func addApp(_ name: String, _ bundleID: String, window title: String, shortcuts: [KeyChord: Action] = [:]) -> MacNode {
        lock.withLock {
            apps[name] = App(name: name, bundleID: bundleID, pid: 100 + Int32(apps.count), shortcuts: shortcuts)
            front = front ?? name
            return openWindow(title, in: name)
        }
    }

    /// Opens a window, which from then on gets the keys of its app. It lies on top, or right behind those of the app in front.
    @discardableResult
    func openWindow(_ title: String, in app: String, at frame: CGRect = FakeMac.windowFrame) -> MacNode {
        lock.withLock {
            let window = add("AXWindow", title, at: frame)
            apps[app]?.windows.append(window.id)
            apps[app]?.window = window.id
            let above = app == front ? 0 : order.lastIndex { apps[front ?? ""]?.windows.contains($0) == true }.map { $0 + 1 } ?? 0
            order.insert(window.id, at: above)
            changed = .now
            return window
        }
    }

    /// The app names its next window then, if it has one.
    func closeWindow(_ window: MacNode) {
        lock.withLock {
            remove(window.id)
            order.removeAll { $0 == window.id }
            for (name, app) in apps where app.windows.contains(window.id) {
                apps[name]?.windows.removeAll { $0 == window.id }
                if app.window == window.id { apps[name]?.window = app.windows.last { $0 != window.id } }
            }
            changed = .now
        }
    }

    // MARK: - The focus

    /// The app that a window belongs to.
    func owner(of window: Int) -> String? {
        lock.withLock { apps.values.first { $0.windows.contains(window) }?.name }
    }

    /// What the keys of the app go to.
    func focus(of app: String) -> Int? {
        lock.withLock { apps[app].flatMap { app in app.window.flatMap { app.focus[$0] } } }
    }

    /// In its own window, whether or not that gets the keys. What belongs to no app counts as something of the one in front.
    func setFocus(to id: Int) {
        let window = root(of: id)
        selected = nil
        guard let app = owner(of: window) else {
            guard let front, let window = apps[front]?.window else { return }
            apps[front]?.focus[window] = id
            return
        }
        apps[app]?.focus[window] = id
    }

    func putFocus(on node: MacNode) {
        lock.withLock {
            setFocus(to: node.id)
            changed = .now
        }
    }

    /// What Return and Space do on a button, in the app whose shortcut calls this.
    func pressFocus() {
        lock.withLock { if let focus = (acting ?? front).flatMap(focus) { activate(focus) } }
    }

    // MARK: - What is in front

    var frontName: String? { lock.withLock { front } }

    /// The panel takes the keyboard, and the app that is in front stays in front.
    func openOwnPanel(_ isOpen: Bool) { lock.withLock { isOwnPanelOpen = isOpen } }

    /// Another app comes up by itself, or the test does not say why.
    func switchTo(_ name: String) {
        lock.withLock {
            bringForward(name)
            (selected, menu, changed) = (nil, nil, .now)
        }
    }

    private func bringForward(_ name: String) {
        front = name
        let own = apps[name]?.windows ?? []
        order = order.filter(own.contains) + order.filter { !own.contains($0) }
    }

    /// Makes it the window that its app takes the keys with, and the app the one in front.
    func bringUp(_ window: Int) {
        guard let app = owner(of: window) else { return }
        if front != app { bringForward(app) }
        apps[app]?.window = window
        order = [window] + order.filter { $0 != window }
    }
}

extension FakeMac: AppOpening {
    func open(_ request: OpenRequest, through gate: InputGate) async throws -> HandsEffect {
        switch request {
        case let .app(name): return try await focus(name, through: gate)
        case let .link(url):
            try gate.check()
            lock.withLock { links.append(url) }
            return .notInSight
        case .folder: throw HandsFailure.system("no such folder")
        }
    }

    func focus(_ name: String, through gate: InputGate) async throws -> HandsEffect {
        guard lock.withLock({ apps[name] != nil }) else { throw HandsFailure.noSuchApp }
        try await Task.sleep(for: launchTime)
        try gate.check()
        switchTo(name)
        return .done
    }
}
