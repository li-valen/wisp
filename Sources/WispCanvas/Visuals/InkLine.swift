import CoreGraphics

/// A straight line in the hand of Wisp's plane. The pen draws it once, and each frame only lays it between two new ends, so it keeps its weight
/// and its small waves however far it is stretched. Many of them go into one path, which costs far less than as many marks.
public struct InkLine: Sendable {
    private let stroke: PlaneStroke

    /// `length` is how long it is as the pen draws it, in points, and `sight` how much of its middle can be seen then.
    public init(length: CGFloat, sight: CGFloat = .infinity, weight: CGFloat, seed: String) {
        stroke = PlaneStroke(line: length, sight: sight, weight: weight, seed: seed)
    }

    /// Adds its outline, as far as it is inside of the frame. `thickness` is a part of its weight, for one that fades in or out.
    public func add(to path: CGMutablePath, from start: CGPoint, to end: CGPoint, within frame: CGRect, thickness: CGFloat = 1) {
        stroke.add(to: path, from: start, to: end, within: frame, thickness: thickness)
    }
}
