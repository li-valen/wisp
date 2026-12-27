import AppKit

/// The window that the person works in.
enum FrontWindow {
    /// Its number, which says nothing about what is in it. Wisp's own windows do not count. This asks for no permission.
    static func number() -> CGWindowID? {
        let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let front = windows.first { window in
            let (layer, owner) = (window[kCGWindowLayer as String] as? Int, window[kCGWindowOwnerPID as String] as? pid_t)
            return layer == 0 && owner != getpid()
        }
        return front?[kCGWindowNumber as String] as? CGWindowID
    }
}
