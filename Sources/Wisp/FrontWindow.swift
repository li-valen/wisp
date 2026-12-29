import AppKit

/// The window that the person works in.
enum FrontWindow {
    struct Seen: Equatable {
        let number: Int
        /// Nil without the permission to record the screen.
        let title: String?
    }

    /// The one of this app that lies on top. Asks the app for nothing.
    static func seen(of app: pid_t) -> Seen? {
        windows().first { $0[kCGWindowLayer as String] as? Int == 0 && $0[kCGWindowOwnerPID as String] as? pid_t == app }.flatMap { window in
            (window[kCGWindowNumber as String] as? Int).map { Seen(number: $0, title: window[kCGWindowName as String] as? String) }
        }
    }

    /// Whether a window of another app than this one is on top at that place, in Quartz global points. Menus count. What belongs to macOS or stays in the background does not:
    /// an Open panel has a process of its own, and still is a part of the app.
    static func isOfAnother(_ place: CGPoint, than app: pid_t) -> Bool {
        isOfAnother(place, than: app, in: windows()) { NSRunningApplication(processIdentifier: $0)?.activationPolicy == .regular }
    }

    static func isOfAnother(_ place: CGPoint, than app: pid_t, in windows: [[String: Any]], isOrdinary: (pid_t) -> Bool) -> Bool {
        let owners = windows.lazy.compactMap { window -> pid_t? in
            guard let owner = window[kCGWindowOwnerPID as String] as? pid_t, window[kCGWindowAlpha as String] as? Double ?? 1 > 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds), frame.contains(place) else { return nil }
            return owner
        }
        return owners.first { $0 == app || $0 != getpid() && isOrdinary($0) }.map { $0 != app } ?? false
    }

    private static func windows() -> [[String: Any]] {
        CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    }

    /// Its number, which says nothing about what is in it. Wisp's own windows do not count. This asks for no permission.
    static func number() -> CGWindowID? {
        let front = windows().first { window in
            let (layer, owner) = (window[kCGWindowLayer as String] as? Int, window[kCGWindowOwnerPID as String] as? pid_t)
            return layer == 0 && owner != getpid()
        }
        return front?[kCGWindowNumber as String] as? CGWindowID
    }
}
