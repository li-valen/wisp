import CoreGraphics
import WispCanvas
import WispVisuals

/// A shape that a matrix has pressed flat. Its outline alone would be a thin line that nobody could tell from others, so it gets as thick as a
/// marker and keeps its color: here is all of it, on one line.
enum PressedInk {
    /// From this thickness on, in points, a shape is on its way to flat.
    static let thin: CGFloat = 4
    private static let line: CGFloat = 2.4
    private static let pressed: CGFloat = 5.5
    private static let halo: CGFloat = 15

    /// Nil for a shape that has an inside.
    static func marks(_ ring: [CGPoint], _ figure: Figure, _ brush: Brush) -> [InkMark]? {
        guard ring.count > 2, let (from, to, width) = axis(of: ring), width < thin else { return nil }
        let part = Ease.smooth(1 - width / thin)
        let weight = max(line + width, line + (pressed - line) * part)
        let route = brush.room.visible([from, to])
        // All of it in one point.
        guard hypot(to.x - from.x, to.y - from.y) > weight else {
            return brush.room.reach.contains(from) ? [.fill(.disc(from, halo / 2), brush.wash(figure)).faded(part), .fill(.disc(from, pressed), brush.ink(figure))] : []
        }
        return route.flatMap { piece -> [InkMark] in
            let grip = StageStroke.Grip(weight: weight, wobble: 0.2, entry: 0.8, exit: 0.8, taper: 6)
            return [.fill(band(piece), brush.wash(figure)).faded(part * figure.reach), .pen(.line(piece, grip, seed: figure.id), brush.ink(figure), upTo: figure.reach)]
        }
    }

    private static func band(_ route: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: route)
        return path.copy(strokingWithWidth: halo, lineCap: .round, lineJoin: .round, miterLimit: 1)
    }

    /// The two ends of a shape along its longest direction, and how wide it is across.
    private static func axis(of ring: [CGPoint]) -> (from: CGPoint, to: CGPoint, width: CGFloat)? {
        let count = CGFloat(ring.count)
        let middle = ring.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x / count, y: $0.y + $1.y / count) }
        guard let far = ring.max(by: { hypot($0.x - middle.x, $0.y - middle.y) < hypot($1.x - middle.x, $1.y - middle.y) }) else { return nil }
        let length = hypot(far.x - middle.x, far.y - middle.y)
        guard length.isFinite else { return nil }
        guard length > 0.01 else { return (middle, middle, 0) }
        let way = CGVector(dx: (far.x - middle.x) / length, dy: (far.y - middle.y) / length)
        let along = ring.map { ($0.x - middle.x) * way.dx + ($0.y - middle.y) * way.dy }
        let across = ring.map { ($0.y - middle.y) * way.dx - ($0.x - middle.x) * way.dy }
        guard let low = along.min(), let high = along.max(), let left = across.min(), let right = across.max() else { return nil }
        func place(_ step: CGFloat) -> CGPoint { CGPoint(x: middle.x + way.dx * step, y: middle.y + way.dy * step) }
        return (place(low), place(high), right - left)
    }
}
