import AppKit
import WispHandsCore

/// The app that a task works in, and its window. The reader, the hands and the settler share one, so that all of them mean the same.
final class TaskWindow: @unchecked Sendable {  // everything mutable is guarded by `lock`
    struct Place: Sendable {
        let app: FrontApp
        /// Nil once it has quit.
        let process: NSRunningApplication?
        /// The window itself, and not a sheet on it. It goes on working on another desktop, where the app names none. Nil until it has named one.
        let window: AXHandle?
        let number: Int?

        var pid: pid_t { app.pid ?? 0 }
        var hasQuit: Bool { process?.isTerminated ?? true }

        func with(_ window: AXHandle?) -> Place {
            Place(app: app, process: process, window: window, number: window.flatMap { WindowCalls.number(of: $0.element) })
        }
    }

    private let lock = NSLock()
    private var current: Place?
    /// When its app last stopped being in front.
    private var leftAt: ContinuousClock.Instant?
    /// When Wisp has borrowed the front for it last.
    private var lentAt: ContinuousClock.Instant?
    private var changes: (any NSObjectProtocol)?

    /// Nil without a task, and for a question that is about what is in front.
    var place: Place? { Workplace.isLeftOut ? nil : lock.withLock { current } }
    var left: ContinuousClock.Instant? { lock.withLock { leftAt } }

    func set(_ place: Place?) {
        lock.withLock {
            if place?.pid != current?.pid { leftAt = nil }
            current = place
            watch(isOn: place != nil)
        }
    }

    /// It comes to the front for a moment now. That is no visit of the person's.
    func comesForward() { lock.withLock { lentAt = .now } }

    /// The app has named a window by now. Not if the task has moved on in the meantime.
    func found(_ window: AXHandle, for place: Place) -> Place {
        let next = place.with(window)
        return lock.withLock {
            guard let now = current, now.pid == place.pid, now.window == nil else { return current ?? next }
            current = next
            return next
        }
    }

    /// Holding the lock.
    private func watch(isOn: Bool) {
        let center = NSWorkspace.shared.notificationCenter
        if isOn, changes == nil {
            changes = center.addObserver(forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: nil) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                self?.wentBehind(app?.processIdentifier)
            }
        } else if !isOn, let changes {
            center.removeObserver(changes)
            self.changes = nil
        }
    }

    func wentBehind(_ app: pid_t?, at now: ContinuousClock.Instant = .now) {
        lock.withLock {
            guard let app, app == current?.pid else { return }
            // macOS tells of it a moment after the loan.
            if let lentAt, lentAt + KeyHold.limit + HandsTiming.front > now { return }
            leftAt = now
        }
    }
}
