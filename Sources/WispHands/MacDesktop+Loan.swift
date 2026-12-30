import AppKit
import ApplicationServices
import WispHandsCore

/// The window of the task in front for a moment, and everything back where it was.
extension MacDesktop {
    /// More than that is not worth the time in which their keys are held back.
    private static let mostCovers = 8

    public func arrangement() throws -> Arrangement {
        guard let place = task.place, let front = Self.frontProcess()?.processIdentifier else { return Arrangement(app: nil) {} }
        let isSameApp = front == place.pid, theirs = isSameApp ? try Self.root(of: front).handle(kAXFocusedWindowAttribute) : nil
        let own: Set<pid_t> = isSameApp ? [getpid()] : [getpid(), front]
        let covers = place.number.map { WindowOrder.stack(over: $0, in: WindowOrder.windows(), without: own) } ?? []
        let window = try theirs.map(Self.base).flatMap { WindowCalls.number(of: $0.element) }
        return Arrangement(app: front, window: window, returnKeys: { theirs?.takeKeys() }) {
            Self.putBack(theirs, under: covers.prefix(Self.mostCovers).map { $0 })
        }
    }

    /// Without the covers the window of the task would now lie over the PDF beside their text. A window that is raised comes right behind those of
    /// the app in front, so the last one goes first.
    private static func putBack(_ theirs: AXHandle?, under covers: [WindowOrder.Window]) {
        var windows: [pid_t: [AXHandle]] = [:]
        for cover in covers.reversed() {
            do {
                let own = try windows[cover.app] ?? self.windows(root(of: cover.app))
                windows[cover.app] = own
                try own.first { WindowCalls.number(of: $0.element) == cover.number }?.raise()
            } catch {
                windows[cover.app] = windows[cover.app] ?? []  // it does not answer, and is not asked again
            }
        }
        theirs?.takeKeys()
    }

    public func comeForward() throws {
        if let place = task.place, let tab = place.tab { return try comeForward(tab, place) }
        guard let place = task.place, let window = place.window, !place.hasQuit else { throw AccessError.unsupported }
        task.comesForward()
        do { try Self.ask { try window.set(kAXMainAttribute, to: kCFBooleanTrue) } } catch let error as AccessError where error != .gone && error != .notAllowed {
            try Self.ask { try window.raise() }
        }
        try Self.ask { try Self.root(of: place.pid).set(kAXFrontmostAttribute, to: kCFBooleanTrue) }
    }

    /// An app that is busy has got the request, as with a press, and does it once it can.
    private static func ask(_ request: () throws -> Void) throws {
        do { try request() } catch AccessError.busy { return }
    }

    /// Gives the keys back to a window of an app that is in front, over all others of it.
    static func bringUp(_ number: Int, of app: pid_t) throws {
        let window = try window(number, of: app)
        window?.takeKeys()
        try window?.raise()
    }

    static func giveKeys(to number: Int, of app: pid_t) throws { try window(number, of: app)?.takeKeys() }

    private static func window(_ number: Int, of app: pid_t) throws -> AXHandle? {
        try windows(root(of: app)).first { WindowCalls.number(of: $0.element) == number }
    }

    static func namedWindow(of app: pid_t) -> Int? {
        do { return try root(of: app).handle(kAXFocusedWindowAttribute).flatMap { WindowCalls.number(of: try base(of: $0).element) } } catch {
            return nil  // it is busy or has quit
        }
    }
}

extension AXHandle {
    func raise() throws { try Self.check(AXUIElementPerformAction(element, kAXRaiseAction as CFString)) }

    /// Of a window: its app gives it the keys.
    func takeKeys() {
        do { try set(kAXMainAttribute, to: kCFBooleanTrue) } catch {
            // The person has closed it.
        }
    }
}
