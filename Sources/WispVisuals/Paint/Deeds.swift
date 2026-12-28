import CoreGraphics
import Foundation
import WispCanvas

/// What was done to a shape, drawn into the finished picture. After a third of a turn a triangle looks as it did before, and without the arrow in it nobody
/// could tell that anything has happened.
struct Deeds {
    private enum Metrics {
        static let line = StageStroke.Grip(weight: 1.7, wobble: 0.3, entry: 0.7, exit: 0.9)
        static let head: CGFloat = 9
        /// The arc inside of a shape, next to the way from its middle to its nearest side.
        static let share: CGFloat = 0.62, largest: CGFloat = 52, least: CGFloat = 18
        /// Between the arcs of two turns.
        static let step: CGFloat = 15
        /// How far the line that something is turned over stands out of it.
        static let over: CGFloat = 20
        static let ink: CGFloat = 0.62
        static let most = 330.0
    }

    let lines: [InkMark]
    /// How far something was turned. Over everything else, as all words are.
    let words: [InkMark]

    init(_ reel: Reel, _ painting: Painting) {
        let figures = reel.still.figures
        var turns = 0
        let marks = reel.beats.flatMap { beat -> [InkMark] in
            guard case let .move(move) = beat.action else { return [] }
            let bodies = figures.filter { beat.targets.contains($0.id) && $0.form.isClosed && $0.before == nil }
            guard let body = bodies.first, let ring = Outline.spots(of: body.form)?.spots, body.form.area > 0 else { return [] }
            let brush = painting.brush(of: body)
            switch move {
            case .shift: return []
            case let .turn(angle, center):
                turns += 1
                return Self.turn(angle, around: brush.room.point(center), brush.room.points(ring), isNamed: !body.label.isEmpty, number: turns - 1, brush)
            case let .flip(spot, along):
                return Self.axis(through: brush.room.point(spot), CGVector(dx: along.x, dy: -along.y), brush.room.points(ring), figures, brush)
            }
        }
        lines = marks.filter { !$0.isWords }
        words = marks.filter(\.isWords)
    }

    private static func turn(_ angle: Double, around center: CGPoint, _ ring: [CGPoint], isNamed: Bool, number: Int, _ brush: Brush) -> [InkMark] {
        let path = CGMutablePath()
        path.addLines(between: ring)
        path.closeSubpath()
        // Around a place outside of it, the shape itself shows how far it has come.
        guard path.contains(center), abs(angle) > 0.02 else { return [] }
        let near = ring.map { $0.gap(to: center) }.min() ?? 0
        let radius = min(Metrics.largest, near * Metrics.share) - CGFloat(number) * Metrics.step
        guard radius >= Metrics.least else { return [] }
        let way = max(-Metrics.most, min(Metrics.most, angle * 180 / .pi)) * .pi / 180
        // Half of it on each side of the top, or of the bottom for the second turn.
        let start = .pi / 2 - way / 2
        let arc = (0 ... 40).map { step -> CGPoint in
            let turn = start + way * Double(step) / 40
            return CGPoint(x: center.x + radius * cos(turn), y: center.y - radius * sin(turn))
        }
        let head = StageStroke.head(at: arc[40], from: arc[36], length: Metrics.head, StageStroke.Grip(weight: 1.7, wobble: 0, exit: 0.65, taper: 5))
        let lines = ([StageStroke.line(arc, Metrics.line, seed: "turn \(number)")] + head).map { InkMark.pen($0, brush.theme.ink).faded(Metrics.ink) }
        guard !isNamed, number == 0 else { return lines }
        let degrees = angle * 180 / .pi, words = InkWords(StageNumber.text(degrees, decimals: StageNumber.decimals(for: degrees)) + "\u{00B0}", .tick)
        guard words.size.width < radius * 1.7 else { return lines }
        // The middle of the arc is open below, so the words stand a little under the center.
        let corner = CGPoint(x: center.x - words.size.width / 2, y: center.y - words.size.height / 2)
        return lines + [.words(words, at: corner, brush.theme.softInk)]
    }

    private static func axis(through point: CGPoint, _ way: CGVector, _ ring: [CGPoint], _ figures: [Figure], _ brush: Brush) -> [InkMark] {
        let along = ring.map { ($0.x - point.x) * way.dx + ($0.y - point.y) * way.dy }
        guard let low = along.min(), let high = along.max() else { return [] }
        func place(_ step: CGFloat) -> CGPoint { CGPoint(x: point.x + way.dx * step, y: point.y + way.dy * step) }
        func isOn(_ place: CGPoint) -> Bool { abs((place.x - point.x) * way.dy - (place.y - point.y) * way.dx) < 4 }
        // Whoever has drawn that line already does not need it twice.
        let isThere = figures.contains { figure in
            guard case let .line(spots) = figure.form, spots.count == 2 else { return false }
            return brush.room.points(spots).allSatisfy(isOn)
        }
        guard !isThere else { return [] }
        return brush.room.visible([place(low - Metrics.over), place(high + Metrics.over)]).flatMap { StageStroke.dashes($0, Metrics.line, on: 6, off: 6, seed: "axis") }
            .map { .pen($0, brush.theme.ink).faded(Metrics.ink) }
    }
}

private extension StageForm {
    var area: Double { Self.area(of: self) ?? 0 }
}
