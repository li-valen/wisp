import AppKit
import ImageIO
import LiveWatchCore
import ScreenCaptureKit
import UniformTypeIdentifiers
import WispCore
import WispHandsCore

/// One display as Claude sees it, and where that display sits in AppKit's global, bottom-left space.
struct CapturedScreen: Sendable {
    let image: ScreenImage
    let displayFrame: CGRect
    let hasCursor: Bool
    /// Takes the same display again, large enough to read small print. See `Shot.takeSharp`.
    var takeSharp: Shot.Sharp?
    /// What was in front then. Only known while something is to be remembered for single apps, see `Memory`.
    var app: KnownApp?
    /// Where all windows were when it was taken, the frontmost first. Marks stand on these. Nil when nobody looked.
    var desk: [DeskWindow]?
    /// Takes one part of it as sharp as the display is, to show it larger. See `Shot.takePart`.
    var takePart: Shot.Part?

    /// Where it is and how large its picture was, for finding places on it later.
    var withoutPicture: CapturedScreen {
        CapturedScreen(image: ScreenImage(jpeg: Data(), label: image.label, size: image.size), displayFrame: displayFrame, hasCursor: hasCursor)
    }
}

extension [CapturedScreen] {
    /// The spot on the desktop that Claude means, on the screen it named or else the one with the pointer. Nil for a screen
    /// that does not exist, or that was unplugged or moved since the picture: a guess would label the wrong thing.
    func place(of target: PointTarget, on displayFrames: [CGRect]) -> CGPoint? {
        guard let screen = screen(for: target), displayFrames.contains(screen.displayFrame) else { return nil }
        return CoordinateMapper.globalPoint(
            x: target.x, y: target.y, image: screen.image.size, displayFrame: screen.displayFrame
        )
    }

    func standing(on desk: [DeskWindow]?) -> [CapturedScreen] {
        map { screen in
            var next = screen
            next.desk = desk
            return next
        }
    }

    private func screen(for target: PointTarget) -> CapturedScreen? {
        guard let number = target.screen else { return first(where: \.hasCursor) ?? first }
        return indices.contains(number - 1) ? self[number - 1] : nil
    }
}

/// One display that a picture can be taken of.
struct Shot: Sendable {
    let displayFrame: CGRect
    /// Whether Wisp's own windows are left out of the picture.
    let hidesWisp: Bool
    /// Whether a window is open there that no picture may show, see `LeftOutApps`. The picture shows what lies behind it, and Claude has to know that.
    var leavesOut = false
    /// The processes that its pictures leave out for that. One that has opened its first window since is not among them.
    var hiddenProcesses: Set<Int32> = []
    let take: @Sendable () async throws -> CGImage
    /// Takes all of it in a larger picture, to read a proof in. No side gets longer than the number it is given.
    var takeSharp: Sharp?
    /// Takes only this part of it at full sharpness, in points from its top left corner. Nil when nobody needs that.
    var takePart: Part?
    /// The same display without the mouse pointer in its pictures. Nil when there is none in them anyway, as in a stand-in.
    var withoutPointer: (@Sendable () -> Shot)?

    /// Takes the same display with nothing in it but the window with that number. Nil if it is not found. It is looked up anew each time.
    var takeWindow: Window?
    typealias Window = @Sendable (Int) async throws -> CGImage?
    typealias Sharp = @Sendable (Int) async throws -> CGImage
    typealias Part = @Sendable (CGRect) async throws -> CGImage
}

/// Takes the pictures that go with a question. Tests and the speed bench put stand-ins here.
@MainActor
struct Camera {
    /// Finds every display, in the order macOS lists them.
    let find: () async throws -> [Shot]
    var displayFrames: () -> [CGRect] = { NSScreen.screens.map(\.frame) }
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    /// Watches the screens while a task is carried out. The pictures of a question never come from it. A stand-in has none, so that no test
    /// captures anything.
    var feed: (() -> any LiveFeed)?
    /// Where all windows are, see `WindowWatch.desk`. A stand-in has none, so that no test looks at the windows of this Mac.
    var windows: (@Sendable () -> [DeskWindow]?)?
    /// Which processes have a window on the screen now that no picture may show. A stand-in has none.
    var leftOut: (@Sendable () -> Set<Int32>)?
    /// Takes a picture for the person to keep. A stand-in has none, or a made-up one.
    var snapshot: SnapshotTaker?

    static let screens = Camera(
        find: ScreenCapture.shots, feed: liveScreen, windows: { WindowWatch.desk(asking: []) }, leftOut: { LeftOutWindows.processes() },
        snapshot: ScreenShooter.take
    )

    /// Captures every display now, the one under the pointer first. `earlier` is a search that was started ahead of time. It
    /// saves the wait, but only counts if the displays are still where they were.
    /// - Parameter isPointing: False while the pointer is on Wisp's panel. No picture shows that, so the arrow would stand on whatever is behind it.
    func capture(found earlier: Task<[Shot], Error>? = nil, isPointing: Bool = true) async throws -> [CapturedScreen] {
        let pointer = pointer()  // before anything that takes time, while it is still where the user meant
        let shots = try await usableShots(from: earlier).map { isPointing ? $0 : $0.withoutPointer?() ?? $0 }
        // At the very top of a screen the pointer's y equals maxY, which CGRect.contains would call outside.
        let hasCursor = { (shot: Shot) in NSMouseInRect(pointer, shot.displayFrame, false) }
        let (near, others) = (shots.filter(hasCursor), shots.filter { !hasCursor($0) })
        // Beside the pictures, which take many times as long.
        async let desk = Self.desk(windows)
        let screens = try await isPointing ? ScreenCapture.develop(near, others) : ScreenCapture.develop([], near + others)
        return await screens.standing(on: desk)
    }

    /// Off the main thread.
    private nonisolated static func desk(_ windows: (@Sendable () -> [DeskWindow]?)?) async -> [DeskWindow]? { windows?() }

    func usableShots(from earlier: Task<[Shot], Error>?) async throws -> [Shot] {
        guard let earlier else { return try await find() }
        // A failure is not lost: the search is repeated, and reports it.
        let open = await openLeftOut()
        guard let shots = try? await earlier.value, shots.allSatisfy({ $0.hidesWisp && open.isSubset(of: $0.hiddenProcesses) }),
              shots.map(\.displayFrame) == displayFrames() else { return try await find() }
        return shots
    }

    func openLeftOut() async -> Set<Int32> { await Self.processes(leftOut) }

    /// Off the main thread.
    private nonisolated static func processes(_ leftOut: (@Sendable () -> Set<Int32>)?) async -> Set<Int32> { leftOut?() ?? [] }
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
    nonisolated static let usualEdge = 1600
    /// The longest side of a picture for reading a proof. Claude looks at up to 2576 pixels. Claude Code (2.1.296) shrinks what is over
    /// 2000 on its way and leaves the label as it was, so marks could land on another line. Up to 2000, the picture stays as it is.
    /// OpenAI shrinks what is over 2048 for many of its models, so other models get no more either.
    nonisolated static func sharpEdge(via connection: ConnectionKind) -> Int { connection == .apiKey ? 2576 : 2000 }
    nonisolated private static let rehearsalEdge = 16
    /// Under a picture that leaves something out. It names no app.
    nonisolated static let leftOutNote = "a password manager is open there and left out"
    /// From here on it is the menu bar, where such an app may have an icon.
    private static let menuBarLayer = 24
    /// Text from 9 points up reads as well as at 0.8, in a quarter to a third less data. At 0.4 colored text suffers.
    nonisolated private static let jpegQuality = 0.6

    /// Takes one tiny picture and throws it away, only to have macOS ask what it asks before a first picture.
    static func rehearse() async throws {
        try await readingErrors(hasLimit: false) {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first else { throw ScreenCaptureError.noDisplay }
            let configuration = SCStreamConfiguration()
            configuration.width = rehearsalEdge
            configuration.height = rehearsalEdge
            let filter = SCContentFilter(display: display, excludingWindows: [])
            _ = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        }
    }

    /// - Parameter hasLimit: Not where macOS asks the person something first. Being cancelled always ends it.
    nonisolated static func readingErrors<Result>(hasLimit: Bool = true, _ capture: @escaping @Sendable () async throws -> Result) async throws -> Result {
        // Asking ScreenCaptureKit without permission would put up a system prompt in the middle of a question.
        guard CGPreflightScreenCaptureAccess() else { throw ScreenCaptureError.permissionNeeded }

        do {
            return try await ScreenCall.answer(within: hasLimit ? ScreenCall.patience : .seconds(3600), capture)
        } catch let error as SCStreamError where error.code == .userDeclined {
            throw ScreenCaptureError.permissionNeeded
        } catch let error as SCStreamError {
            throw ScreenCaptureError.captureFailed(error.localizedDescription)
        } catch let error as ScreenCall.Unanswered {
            throw ScreenCaptureError.captureFailed(error.localizedDescription)
        }
    }

    /// Displays without an NSScreen, such as the copies in a mirrored set, are left out: nothing could be drawn on them.
    static func shots() async throws -> [Shot] {
        try await readingErrors { try await findShots() }
    }

    private static func findShots() async throws -> [Shot] {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let ownProcess = ProcessInfo.processInfo.processIdentifier
        let ownApps = content.applications.filter { $0.processID == ownProcess }
        let leftOut = content.applications.filter { LeftOutApps.contains($0.bundleIdentifier) }
        return NSScreen.screens.compactMap { screen in
            guard let display = content.displays.first(where: { $0.displayID == screen.wispDisplayID }) else { return nil }
            let filter = SCContentFilter(display: display, excludingApplications: ownApps + leftOut, exceptingWindows: [])
            let leavesOut = content.windows.contains { window in
                window.isOnScreen && window.windowLayer < menuBarLayer && window.frame.intersects(display.frame)
                    && LeftOutApps.contains(window.owningApplication?.bundleIdentifier ?? "")
            }
            var shot = shot(of: filter, at: screen.frame, hidesWisp: !ownApps.isEmpty, leavesOut: leavesOut, hidden: Set(leftOut.map(\.processID)))
            shot.takeWindow = { number in
                try await readingErrors { try await WindowPicture.take(of: number, on: display, size: pictureSize(of: filter)) }
            }
            return shot
        }
    }

    private nonisolated static func shot(of filter: SCContentFilter, at frame: CGRect, hidesWisp: Bool, leavesOut: Bool, hidden: Set<Int32>, showsPointer: Bool = true) -> Shot {
        var shot = Shot(displayFrame: frame, hidesWisp: hidesWisp, leavesOut: leavesOut, hiddenProcesses: hidden) {
            try await readingErrors { try await picture(of: filter, showsPointer: showsPointer) }
        } takeSharp: { edge in
            try LeftOutWindows.check(hidden)
            return try await readingErrors { try await picture(of: filter, maxEdge: edge, showsPointer: showsPointer) }
        } takePart: { part in
            // These two can come seconds later, and then without the look in `usableShots`.
            try LeftOutWindows.check(hidden)
            return try await readingErrors { try await CloseUp.picture(of: part, on: filter) }
        }
        if showsPointer { shot.withoutPointer = { Self.shot(of: filter, at: frame, hidesWisp: hidesWisp, leavesOut: leavesOut, hidden: hidden, showsPointer: false) } }
        return shot
    }

    private nonisolated static func picture(of filter: SCContentFilter, maxEdge: Int = usualEdge, showsPointer: Bool) async throws -> CGImage {
        let size = pictureSize(of: filter, maxEdge: maxEdge)
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration(for: size, showsPointer: showsPointer))
    }

    nonisolated static func configuration(for size: PixelSize, showsPointer: Bool) -> SCStreamConfiguration {
        let configuration = SCStreamConfiguration()
        configuration.width = size.width
        configuration.height = size.height
        configuration.showsCursor = showsPointer
        configuration.colorSpaceName = CGColorSpace.sRGB
        return configuration
    }

    private nonisolated static func pictureSize(of filter: SCContentFilter, maxEdge: Int = usualEdge) -> PixelSize {
        let scale = CGFloat(filter.pointPixelScale)
        return pictureSize(for: PixelSize(
            width: Int((filter.contentRect.width * scale).rounded()), height: Int((filter.contentRect.height * scale).rounded())
        ), maxEdge: maxEdge)
    }

    /// The size a display with this many pixels is sent at. Even, unless it is a sharper one: a live picture always is, because two pixels
    /// share a color there, and a pixel of the question's picture has to be the same place in it.
    nonisolated static func pictureSize(for native: PixelSize, maxEdge: Int = usualEdge) -> PixelSize {
        let size = ImageSizing.claudeSize(for: native, maxEdge: maxEdge)
        guard maxEdge == usualEdge else { return size }
        return PixelSize(width: max(size.width / 2 * 2, 2), height: max(size.height / 2 * 2, 2))
    }

    /// Takes and encodes all pictures at the same time. A picture's place in the result, counted from 1, is the screen number
    /// in its label, so one failed display fails the whole call instead of shifting the numbers.
    nonisolated static func develop(_ underPointer: [Shot], _ others: [Shot]) async throws -> [CapturedScreen] {
        let shots = underPointer + others
        guard !shots.isEmpty else { throw ScreenCaptureError.noDisplay }
        return try await withThrowingTaskGroup(of: (Int, CapturedScreen).self) { group in
            for (index, shot) in shots.enumerated() {
                let hasCursor = index < underPointer.count
                let label = label(number: index + 1, of: shots.count, hasCursor: hasCursor)
                group.addTask { (index, try await develop(shot, label: label, hasCursor: hasCursor)) }
            }
            let screens = try await group.reduce(into: [Int: CapturedScreen]()) { $0[$1.0] = $1.1 }
            return shots.indices.compactMap { screens[$0] }
        }
    }

    nonisolated static func develop(_ shot: Shot, label: String, hasCursor: Bool) async throws -> CapturedScreen {
        let picture = try await shot.take()
        let size = PixelSize(width: picture.width, height: picture.height)
        let image = ScreenImage(jpeg: try jpeg(from: picture), label: shot.leavesOut ? label + ", " + leftOutNote : label, size: size)
        return CapturedScreen(image: image, displayFrame: shot.displayFrame, hasCursor: hasCursor, takeSharp: shot.takeSharp, takePart: shot.takePart)
    }

    /// The pixel size is not repeated here: `ClaudeRequestBuilder` adds it from `ScreenImage.size`.
    nonisolated static func label(number: Int, of count: Int, hasCursor: Bool) -> String {
        let position = count == 1 ? "The only screen" : "Screen \(number) of \(count)"
        return hasCursor ? "\(position), with the mouse pointer on it" : position
    }

    nonisolated static func jpeg(from picture: CGImage) throws -> Data {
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

extension NSScreen {
    var wispDisplayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }
}
