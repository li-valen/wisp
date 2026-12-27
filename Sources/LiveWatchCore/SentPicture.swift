import CoreGraphics
import WispHandsCore

/// A picture as Claude has it. Lives as long as the task, in memory only.
public struct SentPicture: Sendable {
    /// Under the number Claude uses for it. A part of a display has a number of its own, and its size and place are the
    /// part's, so `screen.point(of:)` is right for both.
    public let screen: ScreenFrame
    public let display: CGDirectDisplayID
    /// Which pixels of the display's picture it shows.
    public let part: PixelRect
    /// How it looks to Claude, as large as `part`. For a whole display, the parts sent later are filled in.
    public let gray: GrayImage

    public init(screen: ScreenFrame, display: CGDirectDisplayID, part: PixelRect, gray: GrayImage) {
        self.screen = screen
        self.display = display
        self.part = part
        self.gray = gray
    }
}

/// Where a part of a screen begins on it: add this to the pixels of the part.
public struct PartOrigin: Equatable, Sendable {
    /// The number of the whole screen.
    public let screen: Int
    public let x: Int
    public let y: Int

    public init(screen: Int, x: Int, y: Int) {
        (self.screen, self.x, self.y) = (screen, x, y)
    }
}

/// What Claude has seen in this task.
public protocol SentPictures: Sendable {
    /// Whether the live view is on for a task and knows what Claude has. If not, the hands do what they would without any of this.
    var isOpen: Bool { get async }
    /// The picture that a pixel with this screen number means. Nil if Claude has none.
    func picture(number: Int) async -> SentPicture?
}

extension SentPictures {
    /// For stand-ins, which have what the test gives them.
    public var isOpen: Bool { true }
}

/// How much of a display Claude has to see again.
public enum PictureNeed: Equatable, Sendable {
    /// It looks like what Claude has.
    case nothing
    /// Only this is new, in pixels of the display's picture.
    case part(PixelRect)
    case whole
}

/// Whether Claude still has the pictures of the turns before.
public enum PictureMemory: Equatable, Sendable {
    /// The `claude` process of the plan remembers every turn of a task.
    case kept
    /// With the API key each request stands alone and earlier turns are sent as text, so every turn needs whole pictures.
    case forgotten
}
