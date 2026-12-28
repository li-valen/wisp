import AppKit
import LiveWatchCore
import ScreenCaptureKit
import WispHandsCore

/// The displays of this Mac.
struct MacScreens: ScreenFinding {
    let pictureSize: @Sendable (_ width: Int, _ height: Int) -> (width: Int, height: Int)

    var isAllowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Displays without an NSScreen, such as the copies in a mirrored set, are left out, as in Wisp's `ScreenCapture`.
    func find() async throws -> [any DisplaySource] {
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            throw LiveFeedError(capturing: error)
        }
        let ownProcess = ProcessInfo.processInfo.processIdentifier
        let ownApps = content.applications.filter { $0.processID == ownProcess }
        let leftOut = content.applications.filter { LeftOutApps.contains($0.bundleIdentifier) }
        // The first screen is the one with the menu bar.
        return await Self.screenIDs().compactMap { id in
            guard let display = content.displays.first(where: { $0.displayID == id }) else { return nil }
            let filter = SCContentFilter(display: display, excludingApplications: ownApps + leftOut, exceptingWindows: [])
            return MacDisplay(display: Self.display(id, filter, pictureSize), hidesWisp: !ownApps.isEmpty, filter: filter)
        }
    }

    func changes() -> AsyncStream<ScreensChange> {
        Self.changes(displays: .default, workspace: NSWorkspace.shared.notificationCenter)
    }

    static func changes(displays: NotificationCenter, workspace: NotificationCenter) -> AsyncStream<ScreensChange> {
        AsyncStream { continuation in
            let observers = [
                Observer(displays, NSApplication.didChangeScreenParametersNotification) { continuation.yield(.displays) },
                Observer(workspace, NSWorkspace.screensDidWakeNotification) { continuation.yield(.woke) },
            ]
            continuation.onTermination = { _ in observers.forEach { $0.stop() } }
        }
    }

    @MainActor
    private static func screenIDs() -> [CGDirectDisplayID] {
        NSScreen.screens.compactMap {
            $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
        }
    }

    private static func display(
        _ id: CGDirectDisplayID, _ filter: SCContentFilter,
        _ pictureSize: (_ width: Int, _ height: Int) -> (width: Int, height: Int)
    ) -> LiveDisplay {
        let scale = CGFloat(filter.pointPixelScale)
        let size = evenSize(pictureSize(
            Int((filter.contentRect.width * scale).rounded()), Int((filter.contentRect.height * scale).rounded())
        ))
        return LiveDisplay(id: id, pixelWidth: size.width, pixelHeight: size.height, frame: CGDisplayBounds(id))
    }

    /// Two pixels share a color in each direction, so an odd size may come out as another one. One pixel less is not missed.
    static func evenSize(_ size: (width: Int, height: Int)) -> (width: Int, height: Int) {
        (max(size.width / 2 * 2, 2), max(size.height / 2 * 2, 2))
    }
}

private final class Observer: @unchecked Sendable {  // never changes, and the center can be used from any thread
    private let center: NotificationCenter
    private let token: any NSObjectProtocol

    init(_ center: NotificationCenter, _ name: Notification.Name, _ report: @escaping @Sendable () -> Void) {
        self.center = center
        token = center.addObserver(forName: name, object: nil, queue: nil) { _ in report() }
    }

    func stop() { center.removeObserver(token) }
}

extension LiveFeedError {
    /// Why ScreenCaptureKit refused. Its reasons are about the capture, never about what is on the screen.
    init(capturing error: Error) {
        if let known = error as? LiveFeedError {
            self = known
            return
        }
        let reason = error as NSError
        switch (error as? SCStreamError)?.code {
        case .userDeclined: self = .notAllowed
        case .userStopped: self = .endedByUser
        default: self = .failed("\(reason.localizedDescription) (\(reason.domain) \(reason.code))")
        }
    }
}
