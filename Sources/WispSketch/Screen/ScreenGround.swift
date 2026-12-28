import CoreGraphics
import WispCanvas

/// One screen that notes are drawn on, in points with the origin at the top left.
public struct ScreenGround: Sendable {
    public let size: CGSize
    /// The size of the picture that the notes are measured in.
    public let screenshot: CGSize
    /// What nothing may cover: marks and labels that are there.
    public let taken: [CGRect]
    /// How much there is to read in a place. A letter has about ten.
    public let busy: @Sendable (CGRect) -> CGFloat
    /// The color in which a line and a label can be seen there.
    public let tint: @Sendable (CGRect) -> MarkTint

    /// Notes stay this far from the edge of the screen.
    private static let margin: CGFloat = 12
    static let busyCost: CGFloat = 0.25
    private static let takenCost: CGFloat = 4

    public init(
        size: CGSize, screenshot: CGSize? = nil, taken: [CGRect] = [], busy: @escaping @Sendable (CGRect) -> CGFloat = { _ in 0 },
        tint: @escaping @Sendable (CGRect) -> MarkTint = { _ in .coral }
    ) {
        (self.size, self.screenshot, self.taken, self.busy, self.tint) = (size, screenshot ?? size, taken, busy, tint)
    }

    var bounds: CGRect { CGRect(origin: .zero, size: size) }
    var room: CGRect { bounds.insetBy(dx: Self.margin, dy: Self.margin) }

    func taking(_ more: [CGRect]) -> ScreenGround { ScreenGround(size: size, screenshot: screenshot, taken: taken + more, busy: busy, tint: tint) }

    /// An area of the picture on the screen. Nil when nothing of it is there.
    func points(_ area: CGRect) -> CGRect? {
        let (across, up) = (size.width / max(screenshot.width, 1), size.height / max(screenshot.height, 1))
        let points = CGRect(x: area.minX * across, y: area.minY * up, width: area.width * across, height: area.height * up).intersection(bounds)
        return points.isNull || points.width < 1 || points.height < 1 ? nil : points
    }

    /// Moved the shortest way that brings it onto the screen.
    func inside(_ frame: CGRect) -> CGRect {
        CGRect(
            x: max(room.minX, min(frame.minX, room.maxX - frame.width)), y: max(room.minY, min(frame.minY, room.maxY - frame.height)),
            width: frame.width, height: frame.height
        )
    }

    /// The best of some places, which come in order. Nil when all of them would cover what they are about.
    /// - Parameter busyCost: What a letter costs that would be covered, next to a place that is one later in the order.
    func best(_ places: [CGRect], sparing target: CGRect, busyCost: CGFloat = busyCost) -> CGRect? {
        places.map(inside).enumerated().filter { !$0.element.intersects(target) }.map { rank, place in
            (place, busy(place) * busyCost + CGFloat(rank) * 8 + taken.reduce(0) { cost, other in
                let shared = other.intersection(place)
                return cost + (shared.isNull ? 0 : 40 + (shared.width * shared.height).squareRoot() * Self.takenCost) * max(1, busyCost / Self.busyCost)
            })
        }.min { $0.1 < $1.1 }?.0
    }

    /// The part of an area in which there is anything to see. Nil when it is bare, or when nobody knows.
    func ink(in area: CGRect) -> CGRect? {
        let step: CGFloat = 2
        /// The first and the last slice with something in it.
        func ends(_ from: CGFloat, _ to: CGFloat, _ slice: (CGFloat) -> CGRect) -> (CGFloat, CGFloat)? {
            let full = stride(from: from, to: to, by: step).filter { busy(slice($0).intersection(area)) > 0 }
            return full.first.flatMap { first in full.last.map { (first, min($0 + step, to)) } }
        }
        guard let (top, foot) = ends(area.minY, area.maxY, { CGRect(x: area.minX, y: $0, width: area.width, height: step) }),
              let (left, right) = ends(area.minX, area.maxX, { CGRect(x: $0, y: area.minY, width: step, height: area.height) }) else { return nil }
        return CGRect(x: left, y: top, width: right - left, height: foot - top)
    }

    /// Whether something here would hide nothing: no words, nothing that is there already, and not past the edge.
    func isFree(_ frame: CGRect) -> Bool { bounds.insetBy(dx: -4, dy: -4).contains(frame) && busy(frame) <= Self.dirt && !taken.contains { $0.intersects(frame) } }
    /// Less than two letters.
    private static let dirt: CGFloat = 16

    /// Beside a frame: right, left, below and above, for something of this size.
    static func around(_ frame: CGRect, _ size: CGSize, gap: CGFloat) -> [CGRect] {
        let (x, y) = (frame.midX - size.width / 2, frame.midY - size.height / 2)
        return [
            CGPoint(x: frame.maxX + gap, y: y), CGPoint(x: frame.minX - gap - size.width, y: y),
            CGPoint(x: x, y: frame.maxY + gap), CGPoint(x: x, y: frame.minY - gap - size.height),
        ].map { CGRect(origin: $0, size: size) }
    }
}
