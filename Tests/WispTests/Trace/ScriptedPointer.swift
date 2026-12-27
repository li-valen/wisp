import CoreGraphics
import Foundation
import WispCore

/// A pointer that goes along lines by the clock, and waits at the end of the last one.
final class ScriptedPointer: @unchecked Sendable {
    struct Leg {
        let line: [CGPoint]
        let seconds: Double
    }

    private let legs: [Leg]
    private var startedAt: Double?
    /// How often anybody looked.
    private(set) var reads = 0

    init(_ legs: [Leg]) { self.legs = legs }

    static func still(at point: CGPoint) -> ScriptedPointer { ScriptedPointer([Leg(line: [point], seconds: 0)]) }

    var seconds: Double { legs.reduce(0) { $0 + $1.seconds } }

    func start() { startedAt = ProcessInfo.processInfo.systemUptime }

    func place() -> CGPoint {
        reads += 1
        return place(after: startedAt.map { ProcessInfo.processInfo.systemUptime - $0 } ?? 0)
    }

    func place(after seconds: Double) -> CGPoint {
        var rest = seconds
        for leg in legs {
            if rest < leg.seconds { return Self.point(on: leg.line, at: rest / leg.seconds) }
            rest -= leg.seconds
        }
        return legs.last?.line.last ?? .zero
    }

    private static func point(on line: [CGPoint], at part: Double) -> CGPoint {
        let place = CGFloat(part) * CGFloat(line.count - 1)
        let index = min(Int(place), line.count - 2)
        guard index >= 0 else { return line[0] }
        let rest = place - CGFloat(index)
        return CGPoint(x: line[index].x + (line[index + 1].x - line[index].x) * rest, y: line[index].y + (line[index + 1].y - line[index].y) * rest)
    }
}

extension ScriptedPointer.Leg {
    /// Once around the inside of a box, in the oval that touches its sides.
    static func around(_ box: CGRect, seconds: Double = 0.7, sweep: CGFloat = 358) -> Self {
        Self(line: (0 ... 72).map { step in
            let turn = (90 + sweep * CGFloat(step) / 72) * .pi / 180
            return CGPoint(x: box.midX + cos(turn) * box.width / 2, y: box.midY + sin(turn) * box.height / 2)
        }, seconds: seconds)
    }

    /// To and fro under a line of text, twice.
    static func under(_ line: ClosedRange<CGFloat>, y: CGFloat, seconds: Double = 1) -> Self {
        Self(line: (0 ... 4).map { CGPoint(x: $0 % 2 == 0 ? line.lowerBound : line.upperBound, y: y) }, seconds: seconds)
    }

    static func rest(at point: CGPoint, seconds: Double) -> Self { Self(line: [point], seconds: seconds) }

    static func to(_ point: CGPoint, from start: CGPoint, seconds: Double = 0.3) -> Self { Self(line: [start, point], seconds: seconds) }
}
