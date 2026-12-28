import CoreGraphics
import Foundation

// All places on the desktop in this package are Quartz global points: the origin is the top left corner of the main screen
// and y grows downward, as in CGEvent and the accessibility API. Wisp's overlay uses AppKit points; see `QuartzSpace`.

/// One screen: where it is on the desktop and how large its picture is.
public struct ScreenFrame: Equatable, Sendable {
    /// Counts from 1 and stays the same for the whole task.
    public let number: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    /// In Quartz global points.
    public let frame: CGRect

    public init(number: Int, pixelWidth: Int, pixelHeight: Int, frame: CGRect) {
        self.number = number
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.frame = frame
    }

    /// The middle of that pixel on the desktop. Nil outside the picture: clicking the nearest edge instead could set off
    /// a hot corner or the Dock.
    public func point(of pixel: PicturePixel) -> CGPoint? {
        guard pixel.screen == number, (0..<Double(pixelWidth)).contains(pixel.x),
              (0..<Double(pixelHeight)).contains(pixel.y) else { return nil }
        return CGPoint(
            x: frame.minX + (pixel.x.rounded(.down) + 0.5) * frame.width / Double(pixelWidth),
            y: frame.minY + (pixel.y.rounded(.down) + 0.5) * frame.height / Double(pixelHeight)
        )
    }

    /// The pixel that shows this place, or nil when it is on another screen.
    public func pixel(of point: CGPoint) -> PicturePixel? {
        guard frame.contains(point) else { return nil }
        return PicturePixel(
            x: ((point.x - frame.minX) * Double(pixelWidth) / frame.width).rounded(.down),
            y: ((point.y - frame.minY) * Double(pixelHeight) / frame.height).rounded(.down),
            screen: number
        )
    }
}

/// Turns Quartz global coordinates into AppKit's and back. `mainHeight` is the height of the main screen, the one whose
/// AppKit frame starts at zero, and not of the screen with the focus.
public enum QuartzSpace {
    public static func flipped(_ point: CGPoint, mainHeight: CGFloat) -> CGPoint {
        CGPoint(x: point.x, y: mainHeight - point.y)
    }

    public static func flipped(_ rect: CGRect, mainHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: mainHeight - rect.maxY, width: rect.width, height: rect.height)
    }
}

/// The picture of one screen. Never logged or saved.
public struct HandsPicture: Sendable {
    public let jpeg: Data
    /// What Claude is told about it, without its size.
    public let label: String
    public let screen: ScreenFrame

    public init(jpeg: Data, label: String, screen: ScreenFrame) {
        self.jpeg = jpeg
        self.label = label
        self.screen = screen
    }
}

/// The screen at one moment, as Claude gets it at the start of a turn.
public struct ScreenLook: Sendable {
    /// Of every screen in the first turn, later only of the one in use.
    public private(set) var pictures: [HandsPicture]
    /// Every screen of the task, also those without a picture this time.
    public private(set) var screens: [ScreenFrame]
    public let list: ElementList
    /// When that was. What the person did later, Claude has not seen.
    public var takenAt: ContinuousClock.Instant
    /// Whether there is no picture although something may have changed, because nobody can see the window of the task.
    public var isBlind = false
    /// Whether the cursor in the window of the task is where the person has put it.
    public var isCursorTheirs = false
    /// Whether they have gone to another tab, chat or document in the window of the task.
    public var isTabTheirs = false
    /// Whether the person has done anything since they asked. If not, whatever lies over the window of the task has come up by itself.
    public var isTheirDoing = true
    /// The list as text, if that was written ahead of time.
    var written: WrittenList?

    public init(pictures: [HandsPicture], screens: [ScreenFrame], list: ElementList, takenAt: ContinuousClock.Instant = .now) {
        self.pictures = pictures
        self.screens = screens
        self.list = list
        self.takenAt = takenAt
    }

    /// The same moment with other pictures and numbers. Everything else that is known of it stays.
    public func with(_ pictures: [HandsPicture], on screens: [ScreenFrame]) -> ScreenLook {
        var next = self
        (next.pictures, next.screens, next.written) = (pictures, screens, nil)
        return next
    }

    static func withoutList(_ pictures: [HandsPicture]) -> ScreenLook {
        ScreenLook(pictures: pictures, screens: pictures.map(\.screen), list: .nothing)
    }
}

/// Where a command will act and what is there, read right before it runs.
public struct Aim: Equatable, Sendable {
    /// Where the companion flies and the mouse goes. Nil when the command has no place, such as `open`.
    public let point: CGPoint?
    /// Where a drag lets go.
    public let end: CGPoint?
    /// What is there in a few words, for the companion's label.
    public let label: String
    public let context: ActionContext
    /// Whether the person is asked about it next. Until they say yes nothing changes on the screen.
    public internal(set) var isAskedAbout = false
    public internal(set) var theirHands = TheirHands()
    /// What it sets off, if nobody was asked about that. Afterwards it cannot be taken back.
    public internal(set) var unaskedRisk: Risk?

    public init(point: CGPoint? = nil, end: CGPoint? = nil, label: String = "", context: ActionContext = ActionContext()) {
        self.point = point
        self.end = end
        self.label = label
        self.context = context
    }
}

/// What the person does while a step is carried out, as far as the hands go by it.
public struct TheirHands: Equatable, Sendable {
    /// They have touched nothing since they asked, so a page may go into the browser that they are looking at.
    public internal(set) var areWaiting = false
    /// They have used the window that the step is done in, although Wisp was asked for something there. What comes up gets their keys only for a moment.
    public internal(set) var useWindow = false
    /// The wheel turns over another window than the one they write in, so their keys are nothing to it.
    public internal(set) var areBeside = false

    public init(areWaiting: Bool = false, useWindow: Bool = false, areBeside: Bool = false) {
        (self.areWaiting, self.useWindow, self.areBeside) = (areWaiting, useWindow, areBeside)
    }
}
