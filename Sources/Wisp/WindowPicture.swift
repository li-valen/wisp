import CoreGraphics
import ScreenCaptureKit
import WispCore
import WispHandsCore

/// A picture of the one window that a task works in, while the person has something else in front of it. It has the size of the picture of the
/// whole display, and everything in it has the place that it has there, so the pixels that Claude names mean the same as always. The rest is black.
enum WindowPicture {
    /// Nil if there is no such window on that display, and then nothing else may take its place.
    static func take(of number: Int, on display: SCDisplay, size: PixelSize) async throws -> CGImage? {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let window = content.windows.first(where: { Int($0.windowID) == number }),
              !LeftOutApps.contains(window.owningApplication?.bundleIdentifier ?? "") else { return nil }
        return try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(display: display, including: [window]), configuration: configuration(for: window, on: display, size)
        )
    }

    private static func configuration(for window: SCWindow, on display: SCDisplay, _ size: PixelSize) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        (configuration.width, configuration.height) = (size.width, size.height)
        // Without this the window would lie in the top left corner of the picture.
        configuration.sourceRect = CGRect(origin: .zero, size: display.frame.size)
        // The pointer is somewhere else, with the person.
        configuration.showsCursor = false
        configuration.colorSpaceName = CGColorSpace.sRGB
        // Its sheets and popovers. On another desktop it cannot be captured together with them.
        configuration.includeChildWindows = window.isOnScreen
        return configuration
    }
}
