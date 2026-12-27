import AppKit
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers
import WispCore

/// One display as Claude sees it, and where that display sits in AppKit's global, bottom-left space.
struct CapturedScreen: Sendable {
    let image: ScreenImage
    let displayFrame: CGRect
    let hasCursor: Bool
}

extension [CapturedScreen] {
    /// The spot on the desktop that Claude means, on the screen it named or else the one with the pointer. Nil for a screen
    /// that does not exist, or that was unplugged or moved since the picture: a guess would label the wrong thing.
    @MainActor
    func place(of target: PointTarget) -> CGPoint? {
        guard let screen = screen(for: target),
              NSScreen.screens.contains(where: { $0.frame == screen.displayFrame }) else { return nil }
        return CoordinateMapper.globalPoint(
            x: target.x, y: target.y, image: screen.image.size, displayFrame: screen.displayFrame
        )
    }

    private func screen(for target: PointTarget) -> CapturedScreen? {
        guard let number = target.screen else { return first(where: \.hasCursor) ?? first }
        return indices.contains(number - 1) ? self[number - 1] : nil
    }
}

/// One display that a picture can be taken of.
struct Shot: Sendable {
    let displayFrame: CGRect
    let hasCursor: Bool
    let take: @Sendable () async throws -> CGImage
}

/// Takes the pictures that go with a question. Tests and the speed bench put stand-ins here.
@MainActor
struct Camera {
    /// Every display, in the order the pictures are numbered.
    let find: () async throws -> [Shot]

    static let screens = Camera(find: ScreenCapture.shots)

    func capture() async throws -> [CapturedScreen] {
        try await ScreenCapture.develop(try await find())
    }
}

enum ScreenCaptureError: LocalizedError, Equatable {
    case permissionNeeded
    case noDisplay
    case encodingFailed
    case captureFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionNeeded:
            return "Wisp needs Screen Recording permission before it can look at your screen. Allow it in the Wisp panel."
        case .noDisplay:
            return "Wisp could not find a display to look at."
        case .encodingFailed:
            return "Wisp could not prepare the picture of your screen."
        case .captureFailed(let reason):
            return "Wisp could not take a picture of your screen: \(reason)"
        }
    }
}

@MainActor
enum ScreenCapture {
    nonisolated private static let maxEdge = 1600
    private static let rehearsalEdge = 16
    nonisolated private static let jpegQuality = 0.8

    /// Takes one tiny picture and throws it away, only to have macOS ask what it asks before a first picture.
    static func rehearse() async throws {
        try await readingErrors {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first else { throw ScreenCaptureError.noDisplay }
            let configuration = SCStreamConfiguration()
            configuration.width = rehearsalEdge
            configuration.height = rehearsalEdge
            let filter = SCContentFilter(display: display, excludingWindows: [])
            _ = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        }
    }

    private nonisolated static func readingErrors<Result>(_ capture: () async throws -> Result) async throws -> Result {
        // Asking ScreenCaptureKit without permission would put up a system prompt in the middle of a question.
        guard CGPreflightScreenCaptureAccess() else { throw ScreenCaptureError.permissionNeeded }

        do {
            return try await capture()
        } catch let error as SCStreamError where error.code == .userDeclined {
            throw ScreenCaptureError.permissionNeeded
        } catch let error as SCStreamError {
            throw ScreenCaptureError.captureFailed(error.localizedDescription)
        }
    }

    /// Every display, the one under the pointer first. Displays without an NSScreen, such as the copies in a mirrored set,
    /// are left out: nothing could be drawn on them.
    static func shots() async throws -> [Shot] {
        try await readingErrors(findShots)
    }

    private static func findShots() async throws -> [Shot] {
        let pointer = NSEvent.mouseLocation  // before anything that takes time, while it is still where the user meant
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let ownProcess = ProcessInfo.processInfo.processIdentifier
        let ownApps = content.applications.filter { $0.processID == ownProcess }
        let all = NSScreen.screens.compactMap { screen -> Shot? in
            guard let display = content.displays.first(where: { $0.displayID == screen.wispDisplayID }) else { return nil }
            // At the very top of a screen the pointer's y equals maxY, which CGRect.contains would call outside.
            let hasCursor = NSMouseInRect(pointer, screen.frame, false)
            let filter = SCContentFilter(display: display, excludingApplications: ownApps, exceptingWindows: [])
            return Shot(displayFrame: screen.frame, hasCursor: hasCursor) {
                try await readingErrors { try await picture(of: filter) }
            }
        }
        return all.filter(\.hasCursor) + all.filter { !$0.hasCursor }
    }

    private nonisolated static func picture(of filter: SCContentFilter) async throws -> CGImage {
        let scale = CGFloat(filter.pointPixelScale)
        let size = pictureSize(for: PixelSize(
            width: Int((filter.contentRect.width * scale).rounded()),
            height: Int((filter.contentRect.height * scale).rounded())
        ))
        let configuration = SCStreamConfiguration()
        configuration.width = size.width
        configuration.height = size.height
        configuration.showsCursor = true
        configuration.colorSpaceName = CGColorSpace.sRGB
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
    }

    /// The size a display with this many pixels is sent at.
    nonisolated static func pictureSize(for native: PixelSize) -> PixelSize {
        ImageSizing.claudeSize(for: native, maxEdge: maxEdge)
    }

    /// Takes and encodes the pictures. A picture's place in the result, counted from 1, is the screen number in its label, so
    /// one failed display fails the whole call instead of shifting the numbers.
    static func develop(_ shots: [Shot]) async throws -> [CapturedScreen] {
        guard !shots.isEmpty else { throw ScreenCaptureError.noDisplay }
        var captured: [CapturedScreen] = []
        for (index, shot) in shots.enumerated() {
            try Task.checkCancellation()
            captured.append(try await develop(shot, number: index + 1, of: shots.count))
        }
        return captured
    }

    private static func develop(_ shot: Shot, number: Int, of count: Int) async throws -> CapturedScreen {
        let picture = try await shot.take()
        let image = ScreenImage(
            jpeg: try await jpeg(from: picture),
            label: label(number: number, of: count, hasCursor: shot.hasCursor),
            size: PixelSize(width: picture.width, height: picture.height)
        )
        return CapturedScreen(image: image, displayFrame: shot.displayFrame, hasCursor: shot.hasCursor)
    }

    /// The pixel size is not repeated here: `ClaudeRequestBuilder` adds it from `ScreenImage.size`.
    nonisolated static func label(number: Int, of count: Int, hasCursor: Bool) -> String {
        let position = count == 1 ? "The only screen" : "Screen \(number) of \(count)"
        return hasCursor ? "\(position), with the mouse pointer on it" : position
    }

    /// Runs off the main actor, so encoding never holds up the animation.
    nonisolated static func jpeg(from picture: CGImage) async throws -> Data {
        let data = NSMutableData()
        let type = UTType.jpeg.identifier as CFString
        guard let destination = CGImageDestinationCreateWithData(data, type, 1, nil) else {
            throw ScreenCaptureError.encodingFailed
        }
        let options = [kCGImageDestinationLossyCompressionQuality: jpegQuality] as CFDictionary
        CGImageDestinationAddImage(destination, picture, options)
        guard CGImageDestinationFinalize(destination) else { throw ScreenCaptureError.encodingFailed }
        return data as Data
    }
}

private extension NSScreen {
    var wispDisplayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
