import AppKit
import ApplicationServices
import os
import WispHandsCore

/// What the settler listens to.
protocol ScreenEvents: Sendable {
    func start()
    func stop()
    /// When something last changed on the screen.
    var last: ContinuousClock.Instant? { get }
    /// Whether the app in front reports its changes.
    var canHear: Bool { get }
    /// Whether the app in front has a window. Waits for the app, so stay off the main thread.
    func hasWindow() -> Bool
}

/// The accessibility notifications of the app in front, and switches from one app to another. Only the time is noted, never
/// what changed.
final class FrontAppEvents: ScreenEvents, @unchecked Sendable {  // everything mutable is only touched on `queue`
    private static let names = [
        kAXFocusedUIElementChangedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification,
        kAXWindowCreatedNotification, kAXSheetCreatedNotification, kAXCreatedNotification, kAXValueChangedNotification,
        kAXTitleChangedNotification, kAXLayoutChangedNotification, kAXRowCountChangedNotification,
        kAXSelectedRowsChangedNotification, kAXMenuOpenedNotification, kAXMenuClosedNotification, "AXLoadComplete",
    ]
    /// The callback is a C function and cannot hold on to anything, so it needs a place that is always there.
    private static let latest = OSAllocatedUnfairLock<ContinuousClock.Instant?>(initialState: nil)

    private let queue = DispatchQueue(label: "wisp.hands.events", qos: .userInitiated)
    private var switches: (any NSObjectProtocol)?
    private var observer: AXObserver?
    private var isHeard = false

    var last: ContinuousClock.Instant? { Self.latest.withLock { $0 } }
    var canHear: Bool { queue.sync { isHeard } }

    /// Listens once it returns.
    func start() {
        queue.sync {
            guard switches == nil else { return }
            let center = NSWorkspace.shared.notificationCenter
            switches = center.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil
            ) { [weak self] _ in self?.appChanged() }
            follow()
        }
    }

    func stop() {
        queue.sync {
            if let switches { NSWorkspace.shared.notificationCenter.removeObserver(switches) }
            switches = nil
            letGo()
        }
    }

    func hasWindow() -> Bool {
        do { return try MacDesktop().frontWindow() != nil } catch {
            return false  // still starting; the settler asks again until its limit
        }
    }

    private static func note() {
        latest.withLock { $0 = .now }
    }

    private func appChanged() {
        Self.note()
        queue.async { self.follow() }
    }

    /// Moves on to the app that is in front now. If that fails, `canHear` stays false, and the settler waits longer instead.
    private func follow() {
        letGo()
        guard switches != nil, let app = MacDesktop.frontProcess() else { return }
        let root: AXHandle
        do { root = try MacDesktop.root(of: app) } catch { return }
        var made: AXObserver?
        let error = AXObserverCreate(app.processIdentifier, { _, _, _, _ in FrontAppEvents.note() }, &made)
        guard error == .success, let made else { return }
        for name in Self.names {
            let error = AXObserverAddNotification(made, root.element, name as CFString, nil)
            if error == .success { isHeard = true }
            // An app that does not answer would hold up each of these. Others just do not know all the names.
            if error == .cannotComplete { break }
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made), .commonModes)
        observer = made
        Self.note()  // whatever happened in between was missed
    }

    private func letGo() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        observer = nil
        isHeard = false
    }
}
