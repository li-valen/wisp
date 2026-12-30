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
        /// Its page, if accessibility does not reach that. Then everything goes by the browser.
        var tab: PageTab?

        var pid: pid_t { app.pid ?? 0 }
        var hasQuit: Bool { process?.isTerminated ?? true }

        func with(_ window: AXHandle?) -> Place {
            Place(app: app, process: process, window: window, number: window.flatMap { WindowCalls.number(of: $0.element) })
        }

        func with(_ tab: PageTab?) -> Place { Place(app: app, process: process, window: window, number: number, tab: tab) }
    }

    private let lastTyped: @Sendable () -> ContinuousClock.Instant?
    private let lock = NSLock()
    private var current: Place?
    /// When its app last stopped being in front.
    private var leftAt: ContinuousClock.Instant?
    /// When Wisp has borrowed the front for it last.
    private var lentAt: ContinuousClock.Instant?
    /// When each app has come to the front last, as far as somebody has seen it.
    private var arrivals: [pid_t: ContinuousClock.Instant] = [:]
    /// When its window was last found to be the one in front.
    private var inFrontAt: ContinuousClock.Instant?
    /// When the person typed the last letter in its app before they left.
    private var typedAt: ContinuousClock.Instant?
    private var changes: [any NSObjectProtocol] = []
    /// What Wisp has opened in a tab behind, for the next place in that app.
    private var opened: PageTab?
    /// Which tab a window of the task has shown, and what the window was called then.
    private var known: KnownTab?

    struct KnownTab: Sendable {
        let window: Int, title: String
        let tab: PageTab
    }

    /// - Parameter lastTyped: When the person typed their last letter, wherever that was.
    init(lastTyped: @escaping @Sendable () -> ContinuousClock.Instant? = { nil }) { self.lastTyped = lastTyped }

    /// Nil without a task, and for a question that is about what is in front.
    var place: Place? { Workplace.isLeftOut ? nil : lock.withLock { current } }
    var left: ContinuousClock.Instant? { lock.withLock { leftAt } }
    var typed: ContinuousClock.Instant? { lock.withLock { typedAt } }

    func forgetTyping() { lock.withLock { typedAt = nil } }

    func set(_ place: Place?) {
        lock.withLock {
            if place?.pid != current?.pid { (leftAt, typedAt) = (nil, nil) }
            (current, inFrontAt) = (place, nil)
            watch(isOn: place != nil)
        }
    }

    func opens(_ tab: PageTab) { lock.withLock { opened = tab } }
    func takesOpened(in app: pid_t) -> PageTab? {
        lock.withLock {
            defer { opened = nil }
            return opened?.ref.process == app ? opened : nil
        }
    }

    func knows(_ tab: KnownTab) { lock.withLock { known = tab } }
    func knownTab(of window: Int?) -> KnownTab? { lock.withLock { known?.window == window ? known : nil } }

    /// It comes to the front for a moment now. That is no visit of the person's.
    func comesForward() { lock.withLock { (lentAt, inFrontAt) = (.now, nil) } }

    /// The app says that this is where the window is.
    func notes(_ sight: Sight, of place: Place, at now: ContinuousClock.Instant = .now) {
        lock.withLock { if place.pid == current?.pid, place.number == current?.number { inFrontAt = sight == .inFront ? now : nil } }
    }

    func wasInFront(within time: Duration, of now: ContinuousClock.Instant = .now) -> Bool {
        lock.withLock { inFrontAt.map { $0 + time > now } ?? false }
    }

    /// When that app came to the front. Nil if nobody has seen it.
    func came(_ app: pid_t) -> ContinuousClock.Instant? { lock.withLock { arrivals[app] } }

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
        if isOn, changes.isEmpty {
            let hears = { [weak self] (name: Notification.Name, act: @escaping @Sendable (TaskWindow, pid_t?) -> Void) in
                center.addObserver(forName: name, object: nil, queue: nil) { note in
                    let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    if let self { act(self, app?.processIdentifier) }
                }
            }
            changes = [
                hears(NSWorkspace.didDeactivateApplicationNotification) { $0.wentBehind($1) },
                hears(NSWorkspace.didActivateApplicationNotification) { $0.cameForward($1) },
            ]
        } else if !isOn {
            changes.forEach(center.removeObserver)
            (changes, arrivals) = ([], [:])
        }
    }

    func cameForward(_ app: pid_t?, at now: ContinuousClock.Instant = .now) { lock.withLock { if let app { arrivals[app] = now } } }

    func wentBehind(_ app: pid_t?, at now: ContinuousClock.Instant = .now) {
        lock.withLock {
            guard let app, app == current?.pid else { return }
            inFrontAt = nil
            // macOS tells of it a moment after the loan.
            if let lentAt, lentAt + KeyHold.limit + HandsTiming.front > now { return }
            leftAt = now
            // What they typed before it came to the front went somewhere else. If nobody saw it come, it was there from the beginning.
            if let last = lastTyped(), arrivals[app].map({ last >= $0 }) ?? true { typedAt = last }
        }
    }
}
