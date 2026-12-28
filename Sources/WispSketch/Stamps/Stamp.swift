import CoreGraphics
import WispCanvas
import WispVisuals

/// A small drawing: shapes and lines on top of each other, in a box that is 100 high and `width` wide, with y pointing down.
struct Stamp: Sendable {
    let width: Double
    /// The marker of its main part, unless Claude gives it another one.
    let accent: Tint
    let parts: [Part]
    /// Around all of it, for arrows that stop at its edge.
    let hull: [Spot]

    static let height = 100.0

    init(_ width: Double, _ accent: Tint, _ parts: [Part]) {
        (self.width, self.accent, self.parts) = (width, accent, parts)
        hull = Route.hull(parts.flatMap(\.route))
    }

    enum Color: Equatable, Sendable {
        /// The color of the whole drawing.
        case accent
        case tint(Tint)
        /// White as a card on the paper.
        case card
        case paper
        case ink
    }

    struct Part: @unchecked Sendable {
        let route: [Spot]
        let isClosed: Bool
        let fill: Color?
        /// The side away from the light, a touch darker.
        let shade: CGPath?
        let path: CGPath?
        /// Of the line, as a part of the usual one. 0 for none.
        let weight: Double
        let ink: Color
        /// Drawn only on a stamp that is at least this high, in points.
        let least: Double

        /// A shape with color and an outline.
        static func shape(_ ring: [Spot], _ fill: Color, weight: Double = 1, isShaded: Bool = true, from least: Double = 0) -> Part {
            Part(ring, isClosed: true, fill: fill, isShaded: isShaded, weight: weight, least: least)
        }

        /// Color without an outline.
        static func spot(_ ring: [Spot], _ fill: Color = .ink, from least: Double = 0) -> Part {
            Part(ring, isClosed: true, fill: fill, isShaded: false, weight: 0, least: least)
        }

        static func line(_ route: [Spot], weight: Double = 1, ink: Color = .ink, from least: Double = 0) -> Part {
            Part(route, isClosed: false, fill: nil, isShaded: false, weight: weight, ink: ink, least: least)
        }

        private static let light = CGAffineTransform(translationX: -5, y: -4)

        private init(_ route: [Spot], isClosed: Bool, fill: Color?, isShaded: Bool, weight: Double, ink: Color = .ink, least: Double) {
            let path = isClosed ? Route.ring(route) : nil
            var light = Self.light
            shade = isShaded ? path.flatMap { path in path.copy(using: &light).map { path.subtracting($0) } } : nil
            (self.route, self.isClosed, self.fill, self.path, self.weight, self.ink, self.least) = (route, isClosed, fill, path, weight, ink, least)
        }
    }
}
