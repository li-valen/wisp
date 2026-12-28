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
