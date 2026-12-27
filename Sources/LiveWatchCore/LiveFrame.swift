import CoreGraphics
import Foundation
import WispHandsCore

/// One display that is being watched: where it is and how large its pictures are.
///
/// LiveWatch goes by the system's display id. The numbers Claude uses, 1 for the screen with the pointer, only exist once a
/// question is asked, and then stay for the task: `numbered` makes HANDS.md's `ScreenFrame`.
public struct LiveDisplay: Equatable, Sendable {
    public let id: CGDirectDisplayID
    /// Of the picture as Claude gets it, not of the display itself.
    public let pixelWidth: Int
    public let pixelHeight: Int
    /// In Quartz global points: the origin is the top left corner of the main screen and y grows downward.
    public let frame: CGRect

    public init(id: CGDirectDisplayID, pixelWidth: Int, pixelHeight: Int, frame: CGRect) {
        self.id = id
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.frame = frame
    }

    public var bounds: PixelRect { PixelRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight) }

    /// The display, or a part of its picture, as a screen of its own with that number.
    public func numbered(_ number: Int, showing part: PixelRect? = nil) -> ScreenFrame {
        guard let part else {
            return ScreenFrame(number: number, pixelWidth: pixelWidth, pixelHeight: pixelHeight, frame: frame)
        }
        return ScreenFrame(number: number, pixelWidth: part.width, pixelHeight: part.height, frame: place(of: part))
    }

    /// Where those pixels are on the desktop.
    public func place(of area: PixelRect) -> CGRect {
        let (across, down) = pointsPerPixel
        return CGRect(
            x: frame.minX + Double(area.x) * across, y: frame.minY + Double(area.y) * down,
            width: Double(area.width) * across, height: Double(area.height) * down
        )
    }

    /// Every pixel that shows some of that place. Nil when it is on another display.
    public func pixels(of place: CGRect) -> PixelRect? {
        let seen = place.intersection(frame)
        guard !seen.isNull, seen.width > 0, seen.height > 0 else { return nil }
        let (across, down) = pointsPerPixel
        // A hair less, so that an edge that lies on a pixel's edge does not take in the next pixel because of rounding.
        let hair = 1e-6
        let left = Int(((seen.minX - frame.minX) / across + hair).rounded(.down))
        let top = Int(((seen.minY - frame.minY) / down + hair).rounded(.down))
        let right = Int(((seen.maxX - frame.minX) / across - hair).rounded(.up))
        let bottom = Int(((seen.maxY - frame.minY) / down - hair).rounded(.up))
        return PixelRect(x: left, y: top, width: max(right - left, 1), height: max(bottom - top, 1)).intersection(bounds)
    }

    private var pointsPerPixel: (across: Double, down: Double) {
        (frame.width / Double(pixelWidth), frame.height / Double(pixelHeight))
    }
}

/// How a display looked at one moment. It holds on to a buffer of the capture stream, which has only a few: use a frame and
/// let go of it. To remember how something looked, keep `gray`.
public struct LiveFrame: Sendable {
    public let display: LiveDisplay
    /// Counts up over all displays. The same number means the same pixels.
    public let serial: Int
    /// When the display began to look like this.
    public let capturedAt: ContinuousClock.Instant
    /// The last moment at which it is known to have still looked like this. Never before `capturedAt`.
    public let seenAt: ContinuousClock.Instant
    /// As large as the display's picture. The mouse pointer is not in it, so moving the mouse changes nothing.
    public let gray: GrayImage
    public let picture: any FramePicture

    public init(
        display: LiveDisplay, serial: Int, capturedAt: ContinuousClock.Instant, seenAt: ContinuousClock.Instant? = nil,
        gray: GrayImage, picture: any FramePicture
    ) {
        self.display = display
        self.serial = serial
        self.capturedAt = capturedAt
        self.seenAt = max(seenAt ?? capturedAt, capturedAt)
        self.gray = gray
        self.picture = picture
    }

    /// The same picture, still true at that moment.
    public func seen(at moment: ContinuousClock.Instant) -> LiveFrame {
        LiveFrame(
            display: display, serial: serial, capturedAt: capturedAt, seenAt: max(seenAt, moment), gray: gray, picture: picture
        )
    }
}

extension LiveFrame: CustomStringConvertible {
    public var description: String { "display \(display.id), frame \(serial)" }
}

/// The colors of a frame, for Claude.
public protocol FramePicture: Sendable {
    /// That part as a JPEG, one pixel of the picture to one of the JPEG. `pointer` is the tip of the mouse pointer in pixels
    /// of the whole picture; it is drawn in if it lies in the part. Takes about 10 ms for a whole screen, so not on the main
    /// thread. Throws `LiveFeedError.failed`.
    func jpeg(of part: PixelRect, pointer: CGPoint?) throws -> Data
}
