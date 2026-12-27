import CoreGraphics
import WispCanvas
import WispCore

/// The ink of what the person draws with the pointer, as filled shapes. Whoever shows them has nothing to draw, only to lay them
/// down in this order.
enum TraceInk {
    struct Shape {
        let path: CGPath
        let color: CGColor
    }

    /// Cream under plum under coral, like the marks that Wisp makes, but lighter, so that nobody takes one for the other.
    private enum Style {
        static let mark = Pen(weight: 2.8, wobble: 0.4, entry: 0.45, exit: 0.35, taper: 18, overshoot: 12, drift: 0.8)
        static let rim: CGFloat = 3.4, edge: CGFloat = 1.1
        static let rimStrength = 0.92
    }

    /// A mark that counts. `place` puts a point of the desktop where it is drawn, with y pointing down.
    static func mark(_ mark: PointerMark, at place: (CGPoint) -> CGPoint) -> [Shape] {
        // The seed is where the mark is, so it stays as it is when another one comes.
        let (line, seed) = (mark.calmLine.map(place), "trace \(Int(mark.frame.minX)) \(Int(mark.frame.minY))")
        let stroke = mark.shape == .loop ? PenStroke(around: closed(line), pen: Style.mark, seed: seed) : PenStroke(along: line, pen: Style.mark, seed: seed)
        return [
            Shape(path: stroke.widened(by: Style.rim).path, color: Theme.ink.paper.opacity(Style.rimStrength).cgColor),
            Shape(path: stroke.widened(by: Style.edge).path, color: Theme.ink.ink.cgColor),
            Shape(path: stroke.path, color: Theme.ink.accent.cgColor),
        ]
    }

    private static func closed(_ line: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: line)
        path.closeSubpath()
        return path
    }
}
