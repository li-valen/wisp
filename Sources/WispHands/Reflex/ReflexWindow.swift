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

    private static func isSame(_ one: CGRect, _ other: CGRect) -> Bool {
        [one.minX - other.minX, one.minY - other.minY, one.width - other.width, one.height - other.height].allSatisfy { abs($0) < 2 }
    }

    /// Whether it lies elsewhere than in the picture that Claude had. Then its pixels mean something else.
    public func hasMoved(since seen: CGRect?) -> Bool { seen.map { !Self.isSame($0, frame) } ?? false }

    public func trouble(clickedAt place: CGPoint?) -> ReflexRefusal? {
        if IsSecureEventInputEnabled() { return .typingIsProtected }
        return Self.trouble(
            number: number, frame: frame, area: area, clickedAt: place, in: WindowOrder.windows(), screens: MacDesktop().screens(), without: getpid(), whoGets: Self.whoGets
        )
    }

    /// The app that a click at this place would reach. Nil if macOS does not say.
    private static func whoGets(_ place: CGPoint) -> pid_t? {
        var found: AXUIElement?, app: pid_t = 0
        let screen = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(screen, 0.1)
        guard AXUIElementCopyElementAtPosition(screen, Float(place.x), Float(place.y), &found) == .success, let found else { return nil }
        return AXUIElementGetPid(found, &app) == .success ? app : nil
    }

    /// Ordinary windows count wherever they lie over it. Whatever floats, such as a notice in the corner, only where something is clicked.
    static func trouble(
        number: Int, frame: CGRect, area: CGRect, clickedAt place: CGPoint?, in windows: [WindowOrder.Window], screens: [CGRect], without own: pid_t,
        whoGets: (CGPoint) -> pid_t?
    ) -> ReflexRefusal? {
        guard let index = windows.firstIndex(where: { $0.number == number }) else { return .covered }
        let now = windows[index].frame, app = windows[index].app
        guard isSame(now, frame) else { return .moved }
        let isInTheWay = windows[..<index].contains { window in
            guard window.app != own, window.opacity > 0 else { return false }
            let part = window.frame.intersection(area)
            guard !part.isNull, part.width > overlap, part.height > overlap else { return false }
            // The Dock and drawing tools have windows as large as a screen that let clicks through.
            guard window.layer != 0 else { return true }
            guard let place, window.frame.contains(place), !screens.contains(where: { window.frame.contains($0) }) else { return false }
            // Apps around the camera, and widgets, have a window much larger than what one sees of it, and clicks go through the rest.
            return whoGets(place) != app
        }
        return isInTheWay ? .covered : nil
    }
}
