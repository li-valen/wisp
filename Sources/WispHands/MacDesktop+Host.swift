import AppKit
import WispHandsCore

extension MacDesktop {
    /// The bundle id of the process that shows the element, if it is another one than the app. macOS asks its questions from processes of its own,
    /// over whatever is in front. Asks no app.
    public func host(of node: AXHandle, unless app: Int32?) -> String? {
        // An element that cannot say it is gone, and the step finds that out by itself.
        guard let pid = try? node.pid(), pid != app else { return nil }
        return bundleID(of: pid)
    }

    public func bundleID(of process: Int32) -> String? { NSRunningApplication(processIdentifier: process)?.bundleIdentifier }
}
