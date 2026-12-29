import AppKit
import Carbon.HIToolbox
import WispHandsCore

/// The page that a reflex works in.
public struct ReflexPage: Sendable {
    public let process: pid_t
    public let kind: BrowserKind
    public let address: String
    /// Its visible part, in Quartz points.
    public let view: CGRect
}

/// The window that a reflex works in: which part of it, and whether something has come between.
public struct ReflexWindow: Sendable {
    /// Of a window without a page, with its three buttons and its title.
    private static let titleBar = 28.0
    /// The same for a browser whose page cannot be found: tabs, address and bookmarks.
    private static let toolbar = 110.0
    /// Something that lies over a corner by less than this is in nobody's way.
    private static let overlap = 24.0
    private static let smallest = 60.0

    /// In Quartz points.
    public let area: CGRect
    public let page: ReflexPage?
    /// All of the window. The person's mouse counts anywhere in it.
    public let frame: CGRect
    private let number: Int, process: pid_t

    /// Nil if macOS does not say which window it is, or it is too small.
    public static func find(_ app: FrontApp) async -> ReflexWindow? {
        guard let number = app.windowNumber, let process = app.pid, let frame = WindowOrder.windows().first(where: { $0.number == number })?.frame else { return nil }
        let kind = BrowserKind(bundleID: app.bundleID), page = kind == nil ? nil : await page(of: app)
        let window = CGRect(x: frame.minX, y: frame.minY + (kind == nil ? titleBar : toolbar), width: frame.width, height: frame.height - (kind == nil ? titleBar : toolbar))
        let area = (page?.view ?? window).intersection(frame)
        guard !area.isNull, area.width >= smallest, area.height >= smallest else { return nil }
        return ReflexWindow(area: area, page: page, frame: frame, number: number, process: process)
    }

    private static func page(of app: FrontApp) async -> ReflexPage? {
        do {
            let page = try await MacPages().page(of: .app(app), until: .now + .milliseconds(300))
            guard let page, let view = page.view, let kind = BrowserKind(bundleID: page.bundleID) else { return nil }
            return ReflexPage(process: page.process, kind: kind, address: page.address, view: view)
        } catch { return nil }  // then it goes by the window alone
    }

    /// Whether another site is in the window by now. No if nobody says: many games change their title and their path as they go on.
    public func hasLeft(_ app: FrontApp) async -> Bool {
        let anyTitle = FrontApp(name: app.name, bundleID: app.bundleID, pid: app.pid, windowNumber: app.windowNumber)
        guard let page, let now = await Self.page(of: anyTitle) else { return false }
        return Self.isOtherSite(now.address, than: page.address)
    }

    static func isOtherSite(_ one: String, than other: String) -> Bool {
        guard let one = URL(string: one)?.host()?.lowercased(), let other = URL(string: other)?.host()?.lowercased() else { return false }
        return one != other
    }

    private static func isSame(_ one: CGRect, _ other: CGRect) -> Bool {
        [one.minX - other.minX, one.minY - other.minY, one.width - other.width, one.height - other.height].allSatisfy { abs($0) < 2 }
    }

    /// Whether it lies elsewhere than in the picture that Claude had. Then its pixels mean something else.
    public func hasMoved(since seen: CGRect?) -> Bool { seen.map { !Self.isSame($0, frame) } ?? false }

    public func surroundings() -> ReflexSurroundings {
        if IsSecureEventInputEnabled() { return ReflexSurroundings(refusal: .typingIsProtected) }
        return Self.surroundings(
            number: number, frame: frame, area: area, in: WindowOrder.windows(), screens: MacDesktop().screens(), without: getpid(),
            front: MacDesktop.frontProcess()?.processIdentifier
        )
    }

    /// Whether a click there reaches this app, below something that floats: apps around the camera, and widgets, have a window much larger than what one sees of it,
    /// and clicks go through the rest.
    public func reaches(_ place: CGPoint) -> Bool { Self.whoGets(place) == process }

    /// The app that a click at this place would reach. Nil if macOS does not say.
    private static func whoGets(_ place: CGPoint) -> pid_t? {
        var found: AXUIElement?, app: pid_t = 0
        let screen = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(screen, 0.1)
        guard AXUIElementCopyElementAtPosition(screen, Float(place.x), Float(place.y), &found) == .success, let found else { return nil }
        return AXUIElementGetPid(found, &app) == .success ? app : nil
    }

    /// Ordinary windows count wherever they lie over it. Whatever floats, such as a notice in the corner, only where something is clicked.
    /// - Parameter front: The app that has the keys, whose window may lie beside this one. Nil for Wisp itself, or if nobody says.
    static func surroundings(
        number: Int, frame: CGRect, area: CGRect, in windows: [WindowOrder.Window], screens: [CGRect], without own: pid_t, front: pid_t?
    ) -> ReflexSurroundings {
        guard let index = windows.firstIndex(where: { $0.number == number }) else { return ReflexSurroundings(refusal: .covered) }
        guard isSame(windows[index].frame, frame) else { return ReflexSurroundings(refusal: .moved) }
        let over = windows[..<index].filter { window in
            guard window.app != own, window.opacity > 0 else { return false }
            let part = window.frame.intersection(area)
            return !part.isNull && part.width > overlap && part.height > overlap
        }
        if over.contains(where: { $0.layer == 0 }) { return ReflexSurroundings(refusal: .covered) }
        if let front, front != windows[index].app { return ReflexSurroundings(refusal: .notInFront) }
        // The Dock and drawing tools have windows as large as a screen that let clicks through.
        return ReflexSurroundings(floating: over.map(\.frame).filter { window in !screens.contains { window.contains($0) } })
    }
}
