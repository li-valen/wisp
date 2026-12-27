import CoreGraphics

/// Something the person marked with the pointer while asking: what a loop is around, or the line of text that was scrubbed.
/// In AppKit global coordinates, with y pointing up.
public struct PointerMark: Equatable, Sendable {
    public enum Shape: Equatable, Sendable { case loop, line }

    /// How far the place of a scrubbed line reaches above and below the scrub. People go along under the words or right
    /// through them, so there is more above.
    static let above: CGFloat = 19
    static let below: CGFloat = 5
    /// Two marks that share this much of their ground are one place, marked twice.
    private static let sameness: CGFloat = 0.5
    /// More than this is no longer pointing at something.
    public static let most = 3

    public let shape: Shape
    /// The closed way around, or the two ends of the scrub.
    public let line: [CGPoint]
    /// What was marked.
    public let frame: CGRect

    public static func loop(_ line: [CGPoint]) -> PointerMark { PointerMark(shape: .loop, line: line, frame: line.bounds) }

    public static func scrub(from left: CGFloat, to right: CGFloat, y: CGFloat) -> PointerMark {
        PointerMark(
            shape: .line, line: [CGPoint(x: left, y: y), CGPoint(x: right, y: y)],
            frame: CGRect(x: left, y: y - below, width: right - left, height: below + above)
        )
    }

    /// Whether a point of the desktop was marked.
    public func covers(_ point: CGPoint) -> Bool { shape == .loop ? line.encloses(point) : frame.contains(point) }

    func isSamePlace(as other: PointerMark) -> Bool {
        let shared = frame.intersection(other.frame).ground
        return shared > (frame.ground + other.frame.ground - shared) * Self.sameness
    }
}

extension [PointerMark] {
    /// The marks of one question with a new one. A place that is marked again keeps its number, and a mark too many takes the
    /// place of the oldest.
    public func adding(_ mark: PointerMark) -> [PointerMark] {
        contains { $0.isSamePlace(as: mark) } ? self : (self + [mark]).suffix(PointerMark.most)
    }
}

private extension CGRect {
    var ground: CGFloat { isNull ? 0 : width * height }
}
