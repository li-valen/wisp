import CoreGraphics

/// The lines between neighbors on a ring. Each leaves the middle of one side of a node, turns once in the direction of the
/// ring and meets the middle of a side of the next, so that arrowheads stand clear of corners.
enum RingSweep {
    private enum Side: Int, CaseIterable {
        case right, down, left, up

        /// The way out of the node, clockwise from the right, since y points down.
        var heading: CGFloat { CGFloat(rawValue) * .pi / 2 }

        func point(on frame: CGRect) -> CGPoint {
            switch self {
            case .right: return CGPoint(x: frame.maxX, y: frame.midY)
            case .down: return CGPoint(x: frame.midX, y: frame.maxY)
            case .left: return CGPoint(x: frame.minX, y: frame.midY)
            case .up: return CGPoint(x: frame.midX, y: frame.minY)
            }
        }
    }

    /// How far from square a line may meet the side of a node.
    private static let slant: CGFloat = 0.8
    private static let penalty: CGFloat = 4

    /// One line for each node, to the next one. The last leads back to the first.
    static func around(_ nodes: [LaidOutBoard.Node]) -> [EdgeCurve] {
        guard nodes.count > 1 else { return nodes.map { EdgeCurve(start: $0.frame.center, segments: []) } }
        var taken = [Set<Side>](repeating: [], count: nodes.count)
        return nodes.indices.map { index in
            let next = (index + 1) % nodes.count
            let options = Side.allCases.flatMap { from in
                Side.allCases.map { to in
                    (from: from, to: to, curve: Sweep(nodes[index].frame, from, nodes[next].frame, to, ideal: .pi / CGFloat(nodes.count)))
                }
            }
            let costs = options.map { option in
                option.curve.cost + (taken[index].contains(option.from) ? penalty : 0) + (taken[next].contains(option.to) ? penalty : 0)
            }
            let best = options[costs.indices.min { costs[$0] < costs[$1] } ?? 0]
            taken[index].insert(best.from)
            taken[next].insert(best.to)
            return best.curve.curve
        }
    }

    /// A line between two sides.
    private struct Sweep {
        let start: CGPoint
        let end: CGPoint
        /// How far the line turns away from the chord at its start, and back to it at its end.
        let departure: CGFloat
        let arrival: CGFloat
        let ideal: CGFloat

        init(_ from: CGRect, _ fromSide: Side, _ to: CGRect, _ toSide: Side, ideal: CGFloat) {
            start = fromSide.point(on: from)
            end = toSide.point(on: to)
            self.ideal = ideal
            let chord = atan2(end.y - start.y, end.x - start.x)
            departure = Self.turn(chord - fromSide.heading)
            arrival = Self.turn(toSide.heading + .pi - chord)
        }

        private static func turn(_ angle: CGFloat) -> CGFloat { atan2(sin(angle), cos(angle)) }

        /// Low for a line that bends the way a circle would, and high for one that has to double back.
        var cost: CGFloat {
            [departure, arrival].reduce(start.distance(to: end) * 0.001) { sum, bend in
                sum + abs(bend - ideal) + (bend < -0.35 || bend > 1.8 ? penalty : 0)
            }
        }

        /// Part of a circle where the sides of the nodes allow it, so that all lines together look like one ring.
        var curve: EdgeCurve {
            func bend(_ square: CGFloat) -> CGFloat { max(0.15, min(max(ideal * 0.85, square - slant), square + slant)) }
            let (first, last) = (bend(departure), bend(arrival))
            let (chord, sweep) = (atan2(end.y - start.y, end.x - start.x), first + last)
            // The handles of a cubic that follows a circle over the same turn.
            let reach = start.distance(to: end) * 2 / 3 * tan(sweep / 4) / sin(sweep / 2)
            return EdgeCurve(start: start, segments: [.init(
                control1: CGPoint(x: start.x + cos(chord - first) * reach, y: start.y + sin(chord - first) * reach),
                control2: CGPoint(x: end.x - cos(chord + last) * reach, y: end.y - sin(chord + last) * reach), end: end
            )])
        }
    }
}
