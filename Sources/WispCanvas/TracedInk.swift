import CoreGraphics

/// The pen of the marks for what the person draws with the pointer: the loop or line that counts, and the tail behind the hand.
///
/// This is all of the pen that the app gets. It hands out filled shapes, so that whoever shows them can move them by layers and
/// does not have to draw anything 60 times a second.
public struct TracedInk: @unchecked Sendable {
    /// One color of the ink. The first ones lie under the others.
    public struct Layer {
        public let path: CGPath
        public let color: CGColor
    }

    public let layers: [Layer]

    /// Lighter than the marks that Wisp makes, so that nobody takes one for the other.
    private enum Style {
        static let weight: CGFloat = 2.8
        static let edge: CGFloat = 1.8, rim: CGFloat = 4.2
        static let rimStrength = 0.92
        static let pen = InkPen(weight: weight, wobble: 0.5, entry: 0.45, exit: 0.35, taper: 18)
        static let overshoot: CGFloat = 12, drift: CGFloat = 0.8
        /// How far the hand is smoothed, as a part of the shorter side, and how far apart its points are then.
        static let calm: CGFloat = 0.22, spacing: CGFloat = 4
    }

    /// The closed line of a loop as the person drew it, without the tremble. The ends are brought together.
    public static func loop(_ line: [CGPoint], seed: String) -> TracedInk {
        let ring = calmed(line)
        return cased(InkStroke.loop(ring, pen: Style.pen, overshoot: Style.overshoot, drift: Style.drift, seed: inkSeed(seed)))
    }

    public static func line(from start: CGPoint, to end: CGPoint, seed: String) -> TracedInk {
        cased(InkStroke.line([start, end], pen: Style.pen, seed: inkSeed(seed)))
    }

    private static func cased(_ stroke: InkStroke) -> TracedInk {
        let casing = [(Style.rim, CanvasTheme.brandCream.opacity(Style.rimStrength)), (Style.edge, CanvasTheme.brandPlum), (0, CanvasTheme.brandCoral)]
        return TracedInk(layers: casing.map { Layer(path: stroke.widened(by: $0).path(), color: $1.cgColor) })
    }

    /// Takes the mean over a short way around each point. Where the ends do not meet, it leads one over to the other.
    private static func calmed(_ line: [CGPoint]) -> [CGPoint] {
        let box = line.bounds
        let closed = line + line.prefix(1)
        let length = zip(closed, closed.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
        let count = Int(length / Style.spacing)
        guard count > 8 else { return line }
        let route = DiagramRoute(closed)
        let ring = (0 ..< count).map { route.point(at: length * CGFloat($0) / CGFloat(count)) }
        let reach = min(max(Int(min(box.width, box.height) * Style.calm / Style.spacing), 1), count / 8)
        return ring.indices.map { index in
            let near = (-reach ... reach).map { ring[(index + $0 + count) % count] }
            return near.reduce(.zero) { $0 + $1 } * (1 / CGFloat(near.count))
        }
    }

    // MARK: The tail

    private enum Tail {
        /// From the outside in: how wide, how much of the tail it takes, and its color.
        static let layers: [(width: CGFloat, share: CGFloat, color: InkColor)] = [
            (8, 1, CanvasTheme.light.apricot.tint.opacity(0.5)), (5, 0.8, CanvasTheme.brandCoral.opacity(0.9)), (2, 0.4, CanvasTheme.brandCream),
        ]
    }

    /// What trails behind the pointer, oldest first. `life` is 1 where the pointer is now and 0 where the tail is gone.
    public static func tail(_ points: [(place: CGPoint, life: CGFloat)]) -> TracedInk {
        guard points.count > 1 else { return TracedInk(layers: []) }
        return TracedInk(layers: Tail.layers.compactMap { width, share, color in
            let part = points.filter { $0.life > 1 - share }
            guard part.count > 1 else { return nil }
            let halves = part.map { width / 2 * ($0.life - 1 + share) / share }
            return Layer(path: InkStroke(points: part.map(\.place), halfWidths: halves).path(), color: color.cgColor)
        })
    }
}
