import AppKit
import ScreenCaptureKit
import WispHandsCore

/// What a screenshot is to be of.
enum SnapshotRequest: Equatable, Sendable {
    /// A window by its number, or else the frontmost of a process. Without either, the one of the app in front.
    case window(number: Int?, pid: Int32?)
    /// All of the display with this point, in AppKit global coordinates.
    case display(CGPoint)
}

struct Snapshot: Sendable {
    let image: CGImage
    let scale: CGFloat
    /// Where the display is, in AppKit global coordinates. Nil for a window.
    var display: CGRect?
    /// Of a window: whose it is and what it is called.
    var app = "", title = ""
}

/// The window is a password manager's, see `LeftOutApps`.
struct LeftOutWindow: Error {}

typealias SnapshotTaker = @Sendable (SnapshotRequest) async throws -> Snapshot

/// The real screen. No test comes here.
enum ScreenShooter {
    /// Smaller is no window that anybody means.
    private static let smallestWindow: CGFloat = 40

    static func take(_ request: SnapshotRequest) async throws -> Snapshot {
        try await ScreenCapture.readingErrors { try await shoot(request) }
    }

    private static func shoot(_ request: SnapshotRequest) async throws -> Snapshot {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let pointer = await MainActor.run { NSEvent.mouseLocation }
        guard case let .window(number, pid) = request else {
            guard case let .display(point) = request else { throw ScreenCaptureError.noDisplay }
            return try await display(at: point, in: content)
        }
        guard let found = await frontWindow(number, of: pid, in: content) else { return try await display(at: pointer, in: content) }
        return try await window(found)
    }

    private static func frontWindow(_ number: Int?, of pid: Int32?, in content: SCShareableContent) async -> SCWindow? {
        if let number, let window = content.windows.first(where: { Int($0.windowID) == number }) { return window }
        let front = await MainActor.run { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        guard let process = pid ?? front, process != ProcessInfo.processInfo.processIdentifier else { return nil }
        // Front first, which the list of ScreenCaptureKit is not.
        let shown = WindowWatch.desk(asking: []) ?? []
        guard let top = shown.first(where: { $0.process == process && min($0.frame.width, $0.frame.height) >= smallestWindow }) else { return nil }
        return content.windows.first { $0.windowID == top.number }
    }

    private static func window(_ window: SCWindow) async throws -> Snapshot {
        guard !LeftOutApps.contains(window.owningApplication?.bundleIdentifier ?? "") else { throw LeftOutWindow() }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let configuration = configuration(for: filter)
        // With its round corners and nothing around them. The frame gets a shadow of its own.
        configuration.ignoreShadowsSingleWindow = true
        configuration.shouldBeOpaque = false
        configuration.includeChildWindows = true
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        return Snapshot(
            image: image, scale: CGFloat(filter.pointPixelScale), app: window.owningApplication?.applicationName ?? "", title: window.title ?? ""
        )
    }

    private static func display(at point: CGPoint, in content: SCShareableContent) async throws -> Snapshot {
        let screen = await MainActor.run {
            (NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main).map { (frame: $0.frame, id: $0.wispDisplayID) }
        }
        guard let screen, let display = content.displays.first(where: { $0.displayID == screen.id }) else { throw ScreenCaptureError.noDisplay }
        let own = ProcessInfo.processInfo.processIdentifier
        let hidden = content.applications.filter { $0.processID == own || LeftOutApps.contains($0.bundleIdentifier) }
        let filter = SCContentFilter(display: display, excludingApplications: hidden, exceptingWindows: [])
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration(for: filter))
        return Snapshot(image: image, scale: CGFloat(filter.pointPixelScale), display: screen.frame)
    }

    /// At the real resolution of the display, and without the pointer.
    private static func configuration(for filter: SCContentFilter) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        let scale = CGFloat(filter.pointPixelScale)
        configuration.width = Int((filter.contentRect.width * scale).rounded())
        configuration.height = Int((filter.contentRect.height * scale).rounded())
        configuration.showsCursor = false
        configuration.captureResolution = .best
        configuration.colorSpaceName = CGColorSpace.sRGB
        return configuration
    }
}
