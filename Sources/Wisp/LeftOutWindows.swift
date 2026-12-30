import AppKit
import WispHandsCore

/// The windows that no picture may show, as they are right now, see `LeftOutApps`. macOS leaves out the apps that were there when the displays were looked up,
/// so this finds the one that has come since.
enum LeftOutWindows {
    static func processes() -> Set<Int32> {
        processes(in: CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []) {
            NSRunningApplication(processIdentifier: $0)?.bundleIdentifier
        }
    }

    /// Whatever its layer is: the window that asks for a password lies above the others.
    static func processes(in windows: [[String: Any]], bundleID: (Int32) -> String?) -> Set<Int32> {
        Set(windows.compactMap { $0[kCGWindowOwnerPID as String] as? Int32 }).filter { LeftOutApps.contains(bundleID($0) ?? "") }
    }

    /// Throws if one is open that a picture without these would show.
    static func check(_ hidden: Set<Int32>) throws {
        guard processes().isSubset(of: hidden) else { throw ScreenCaptureError.captureFailed("a password manager has just opened") }
    }
}
