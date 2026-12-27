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
    /// Whether the app of the task reports its changes. An app that was not ready to be asked is asked again, so stay off the main
    /// thread.
    func canHear() -> Bool
    /// Whether the app of the task has a window. Waits for the app, so stay off the main thread.
    func hasWindow() -> Bool
}

/// The accessibility notifications of the app that the task works in, and switches from one app to another, unless the person made them. Only
/// the time is noted, never what changed.
final class FrontAppEvents: ScreenEvents, @unchecked Sendable {  // everything mutable is only touched on `queue`
    private static let names = [
        kAXFocusedUIElementChangedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification,
        kAXWindowCreatedNotification, kAXSheetCreatedNotification, kAXCreatedNotification, kAXValueChangedNotification,
        kAXTitleChangedNotification, kAXLayoutChangedNotification, kAXRowCountChangedNotification,
        kAXSelectedRowsChangedNotification, kAXMenuOpenedNotification, kAXMenuClosedNotification, "AXLoadComplete",
    ]
    /// The callback is a C function and cannot hold on to anything, so it needs a place that is always there.
    private static let latest = OSAllocatedUnfairLock<ContinuousClock.Instant?>(initialState: nil)

    private let desktop: MacDesktop
    private let person: Person
    private let queue = DispatchQueue(label: "wisp.hands.events", qos: .userInitiated)
    private var switches: (any NSObjectProtocol)?
    private var observer: AXObserver?
    /// The app the observer belongs to.
    private var root: AXHandle?
    private var heard: pid_t?
    private var wishes = NameWishes()

    /// The desktop has to be the one of the hands: it knows which app the task works in.
    init(desktop: MacDesktop, person: Person) { (self.desktop, self.person) = (desktop, person) }

    var last: ContinuousClock.Instant? { Self.latest.withLock { $0 } }

    func canHear() -> Bool {
        queue.sync {
            guard switches != nil else { return wishes.isHeard }
            // The task may work in another app by now. And right after its launch an app does not answer yet: without this, every wait would
            // stay three times as long.
            if observer == nil || heard != desktop.process()?.processIdentifier { follow() } else if !wishes.isOver { askOn() }
            return wishes.isHeard
        }
    }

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
        do { return try desktop.frontWindow() != nil } catch {
            return false  // still starting; the settler asks again until its limit
        }
    }

    private static func note() {
        latest.withLock { $0 = .now }
    }

    func appChanged() {
        if person.sinceSwitch() > HandsTiming.before { Self.note() }
        queue.async { self.follow() }
    }

    /// Moves on to the app that the task works in now. If that fails, `canHear` tries again, and the settler waits longer meanwhile.
    private func follow() {
        let app = desktop.process()
        // The person may change apps as they like, the task's own is listened to already.
        if observer != nil, app?.processIdentifier == heard { return }
        letGo()
        guard switches != nil, let app else { return }
        let root: AXHandle
        do { root = try MacDesktop.root(of: app) } catch { return }
        var made: AXObserver?
        let error = AXObserverCreate(app.processIdentifier, { _, _, _, _ in FrontAppEvents.note() }, &made)
        guard error == .success, let made else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(made), .commonModes)
        (observer, self.root, heard) = (made, root, app.processIdentifier)
        wishes = NameWishes(Self.names)
        askOn()
    }

    /// Asks for the notifications that the app has not been asked for yet.
    private func askOn() {
        guard let observer, let root else { return }
        wishes = wishes.asking { AXObserverAddNotification(observer, root.element, $0 as CFString, nil) }
        if wishes.isOver { Self.note() }  // whatever happened in between was missed
    }

    private func letGo() {
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        (observer, root, heard) = (nil, nil, nil)
        wishes = NameWishes()
    }
}

/// Which notifications an app still has to be asked for.
struct NameWishes: Equatable {
    /// Nil before there is an app to ask.
    private let left: [String]?
    private let hasOne: Bool

    init() { self.init(nil, hasOne: false) }
    init(_ names: [String]) { self.init(names, hasOne: false) }

    private init(_ left: [String]?, hasOne: Bool) {
        self.left = left
        self.hasOne = hasOne
    }

    /// Whether every name was asked for, so that asking again is no use.
    var isOver: Bool { left?.isEmpty ?? false }
    /// Only once all of them were: an app that is known for half of them would seem quiet while it opens a window.
    var isHeard: Bool { isOver && hasOne }

    /// An app that does not answer would hold up each of these, so the rest waits for the next time. Other errors only say that
    /// it does not know the name.
    func asking(_ ask: (String) -> AXError) -> NameWishes {
        var (rest, hasOne) = (ArraySlice(left ?? []), hasOne)
        while let name = rest.first {
            let error = ask(name)
            if error == .cannotComplete { break }
            hasOne = hasOne || error == .success
            rest = rest.dropFirst()
        }
        return NameWishes(left == nil ? nil : Array(rest), hasOne: hasOne)
    }
}
