import CoreGraphics

/// What the screen looked like at one moment, as far as that can be told without a picture. Two different marks mean that a
/// picture from the first is out of date. It holds nothing that was on the screen.
public struct ScreenMark: Equatable, Sendable {
    /// A hand is never quite still. This is less than half a row of a menu, so it never reaches the next thing.
    private static let pointerSlack = 10.0

    /// Stands for the app in front, its front window and where that is.
    public let front: String
    public let displays: [CGRect]
    /// It is in the picture, and "what is this?" is about the place it points at. So may be any other question, so it always
    /// counts: a list of words that mean the pointer is never complete.
    public let pointer: CGPoint
    /// How often a mouse button was pressed or something was scrolled since the Mac started.
    public let inputs: UInt32
    /// Whether something was circled with the pointer in this hold, or would count as circled if the keys went up now. The question is
    /// then about that, and an early request knows nothing of it.
    public let isCircled: Bool

    public init(front: String, displays: [CGRect], pointer: CGPoint, inputs: UInt32, isCircled: Bool = false) {
        self.front = front
        self.displays = displays
        self.pointer = pointer
        self.inputs = inputs
        self.isCircled = isCircled
    }

    /// The same, with what only the app knows.
    /// - Parameter ownClicks: Clicks in the app's own window, which change nothing on the screen.
    public func with(isCircled: Bool, ownClicks: UInt32 = 0) -> ScreenMark {
        ScreenMark(front: front, displays: displays, pointer: pointer, inputs: inputs &- ownClicks, isCircled: isCircled)
    }

    func isSame(as other: ScreenMark) -> Bool {
        let distance = hypot(pointer.x - other.pointer.x, pointer.y - other.pointer.y)
        return front == other.front && displays == other.displays && inputs == other.inputs && display == other.display
            && isCircled == other.isCircled && distance <= Self.pointerSlack
    }

    /// The first picture is always of the one with the pointer.
    private var display: Int? { displays.firstIndex { $0.contains(pointer) } }
}
