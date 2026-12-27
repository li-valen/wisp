import AppKit

/// The app that the person works in.
@MainActor
enum FrontApp {
    /// Nil while Wisp itself is in front, because that says nothing about what the person works on.
    static func process() -> pid_t? { NSWorkspace.shared.frontmostApplication.flatMap(process(of:)) }

    /// What it is called. Nil while it is Wisp.
    static func name() -> String? {
        NSWorkspace.shared.frontmostApplication.flatMap { process(of: $0) == nil ? nil : $0.localizedName }
    }

    static func process(of app: NSRunningApplication) -> pid_t? {
        app.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : app.processIdentifier
    }
}
