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
        static let rim: CGFloat = 4.2, edge: CGFloat = 1.8
        static let rimStrength = 0.92
        /// The tail is the same pen that only just touches the paper: no edge, and thin where it goes out.
        static let tail: CGFloat = 3.2, tailRim: CGFloat = 3
        static let tailStrength = 0.85, tailRimStrength = 0.6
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

    /// The last bit of the pointer's way, oldest point first.
    static func tail(along line: [CGPoint]) -> [Shape] {
        let length = zip(line, line.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        guard length > 1 else { return [] }
        func stroke(_ weight: CGFloat) -> CGPath {
            PenStroke(along: line, pen: Pen(weight: weight, wobble: 0, entry: 0, exit: 1, taper: length), seed: "tail").path
        }
        return [
            Shape(path: stroke(Style.tail + Style.tailRim), color: Theme.ink.paper.opacity(Style.tailRimStrength).cgColor),
            Shape(path: stroke(Style.tail), color: Theme.ink.accent.opacity(Style.tailStrength).cgColor),
        ]
    }

    private static func closed(_ line: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: line)
        path.closeSubpath()
        return path
    }
}
