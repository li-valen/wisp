import CoreGraphics

/// What the screen looked like at one moment, as far as that can be told without a picture. Two different marks mean that a
/// picture from the first is out of date. It holds nothing that was on the screen.
public struct ScreenMark: Equatable, Sendable {
    /// A hand is never quite still.
    private static let pointerSlack = 24.0

    /// Stands for the app in front, its front window and where that is.
    public let front: String
    public let displays: [CGRect]
    /// It is in the picture, and "what is this?" is about the place it points at.
    public let pointer: CGPoint
    /// How often a mouse button was pressed or something was scrolled since the Mac started.
    public let inputs: UInt32

    public init(front: String, displays: [CGRect], pointer: CGPoint, inputs: UInt32) {
        self.front = front
        self.displays = displays
        self.pointer = pointer
        self.inputs = inputs
    }

    /// `pointerMatters`: otherwise it may be anywhere, as long as it is on the same display. The first picture is always of
    /// that one.
    func isSame(as other: ScreenMark, pointerMatters: Bool) -> Bool {
        guard front == other.front, displays == other.displays, inputs == other.inputs, display == other.display else {
            return false
        }
        let distance = hypot(pointer.x - other.pointer.x, pointer.y - other.pointer.y)
        return !pointerMatters || distance <= Self.pointerSlack
    }

    private var display: Int? { displays.firstIndex { $0.contains(pointer) } }
}
