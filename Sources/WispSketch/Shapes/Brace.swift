import CoreGraphics
import WispCanvas
import WispVisuals

/// A curly brace that holds things together. Its size is its length, and its tip is always as large, so a long one looks like a short one.
enum Brace {
    /// Where the tip points, with y pointing down.
    static let ways: [String: CGVector] = [
        "brace": CGVector(dx: 1, dy: 0), "braceright": CGVector(dx: 1, dy: 0), "braceleft": CGVector(dx: -1, dy: 0),
        "braceup": CGVector(dx: 0, dy: -1), "bracedown": CGVector(dx: 0, dy: 1),
    ]

    static let depth: CGFloat = 16

    /// `middle` is the middle of its length, and of its depth.
    static func route(at middle: CGPoint, length: CGFloat, way: CGVector, depth: CGFloat = depth) -> [CGPoint] {
        curl(length, depth: min(depth, length * 0.3)).map { along, out in
            CGPoint(x: middle.x + way.dx * (out - depth / 2) - way.dy * along, y: middle.y + way.dy * (out - depth / 2) + way.dx * along)
        }
    }

    static func tip(at middle: CGPoint, length: CGFloat, way: CGVector) -> CGPoint {
        let out = min(depth, length * 0.3) - depth / 2
        return CGPoint(x: middle.x + way.dx * out, y: middle.y + way.dy * out)
    }

    /// Along its length from the middle, and away from what it holds.
    private static func curl(_ length: CGFloat, depth: CGFloat) -> [(CGFloat, CGFloat)] {
        let (half, spine) = (length / 2, depth * 0.5)
        let bend = min(depth * 0.9, half / 2)
        func corner(_ from: CGPoint, _ over: CGPoint, _ to: CGPoint) -> [(CGFloat, CGFloat)] {
            (0 ... 8).map { step in
                let part = CGFloat(step) / 8
                func mix(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat) -> CGFloat { a * (1 - part) * (1 - part) + 2 * b * part * (1 - part) + c * part * part }
                return (mix(from.x, over.x, to.x), mix(from.y, over.y, to.y))
            }
        }
        let first = corner(CGPoint(x: -half, y: 0), CGPoint(x: -half, y: spine), CGPoint(x: -half + bend, y: spine))
            + corner(CGPoint(x: -bend, y: spine), CGPoint(x: 0, y: spine), CGPoint(x: 0, y: depth))
        return first + first.reversed().dropFirst().map { (-$0.0, $0.1) }
    }
}
