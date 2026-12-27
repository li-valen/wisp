import CoreGraphics

/// Finds a place for the label of every arrow, clear of all arrows, objects and other labels.
struct DiagramLabeler {
    struct Placed {
        let label: CGRect?
        let tilde: LaidOutDiagram.Tilde?
        /// False when the best place there was still touches something.
        let isClear: Bool
    }

    private struct Spot {
        /// Where along the arrow, from 0 to 1.
        let at: CGFloat
        /// 1 for the side the label should be on, -1 for the other one.
        let side: CGFloat
        let cost: CGFloat
    }

    private struct Found {
        let frame: CGRect
        let spot: Spot
        let clash: CGFloat
    }

    let routed: [DiagramRouter.Routed]
    let boxes: [CGRect]
    private let lines: [DiagramObstacle]
    /// Heads and tails, which are wider than the line.
    private let ends: [[DiagramObstacle]]

    init(routed: [DiagramRouter.Routed], boxes: [CGRect]) {
        self.routed = routed
        self.boxes = boxes
        lines = routed.map { DiagramObstacle($0.route.points, radius: DiagramMetrics.halfWidth($0.link.map.kind)) }
        ends = routed.map(Self.ends)
    }

    /// Every arrow as something to keep away from.
    var obstacles: [DiagramObstacle] { lines + ends.flatMap { $0 } }

    /// Maps that came first choose first, so a label only moves when something new needs its place.
    func placed() -> [Placed] {
        routed.indices.reduce(into: (places: [Placed](), taken: [CGRect]())) { result, index in
            let link = routed[index].link
            let label = link.label.map { find(CGSize(width: $0.width, height: $0.height), for: index, side: link.side, avoiding: result.taken) }
            let taken = result.taken + (label.map { [$0.frame] } ?? [])
            // The sign of an isomorphism goes on the side that the label left free.
            let side = label.map { -link.side * $0.spot.side } ?? link.side
            let tilde = link.map.kind == .iso ? self.tilde(for: index, side: side, avoiding: taken) : nil
            result.places.append(Placed(label: label?.frame, tilde: tilde?.sign, isClear: (label?.clash ?? 0) + (tilde?.clash ?? 0) == 0))
            result.taken = taken + (tilde.map { [$0.frame] } ?? [])
        }.places
    }

    // MARK: Search

    private func find(_ size: CGSize, for index: Int, side: CGFloat, avoiding taken: [CGRect]) -> Found {
        let isAsked = routed[index].link.map.side != nil
        return best(Self.spots(isAsked: isAsked), for: index, avoiding: taken) { spot in
            frame(of: size, for: index, at: spot.at, side: side * spot.side)
        }
    }

    private func tilde(
        for index: Int, side: CGFloat, avoiding taken: [CGRect]
    ) -> (sign: LaidOutDiagram.Tilde, frame: CGRect, clash: CGFloat) {
        let route = routed[index].route
        let reach = DiagramMetrics.halfWidth(.iso) + DiagramMetrics.tildeGap + DiagramMetrics.tildeHalfHeight
        func sign(_ spot: Spot) -> LaidOutDiagram.Tilde {
            let direction = route.direction(at: spot.at * route.length)
            let center = route.point(at: spot.at * route.length) + direction.turnedLeft * (reach * side * spot.side)
            return LaidOutDiagram.Tilde(center: center, direction: direction)
        }
        let (long, short) = (DiagramMetrics.tildeLength, 2 * DiagramMetrics.tildeHalfHeight)
        // The box around a slanted sign meets its own arrow although the sign does not.
        let found = best(Self.spots(isAsked: false), for: index, isBesideLine: false, avoiding: taken) { spot in
            let tilde = sign(spot)
            let (x, y) = (abs(tilde.direction.x), abs(tilde.direction.y))
            return CGRect(middle: tilde.center, size: CGSize(width: x * long + y * short, height: y * long + x * short))
        }
        return (sign(found.spot), found.frame, found.clash)
    }

    private func best(
        _ spots: [Spot], for index: Int, isBesideLine: Bool = true, avoiding taken: [CGRect], _ frame: (Spot) -> CGRect
    ) -> Found {
        let places = spots.map { (spot: $0, frame: frame($0)) }
        let own = ends[index] + (isBesideLine ? [lines[index]] : [])
        // With ample room on the side it belongs to, or else with just enough on either.
        for room in [DiagramMetrics.comfort, DiagramMetrics.clearance] {
            let open = places.first { place in
                (place.spot.side > 0 || room == DiagramMetrics.clearance)
                    && clash(of: place.frame, for: index, own: own, room: room, avoiding: taken) == 0
            }
            if let open { return Found(frame: open.frame, spot: open.spot, clash: 0) }
        }
        let clashes = places.map { place in
            let clash = clash(of: place.frame, for: index, own: own, room: DiagramMetrics.clearance, avoiding: taken)
            return Found(frame: place.frame, spot: place.spot, clash: clash)
        }
        return clashes.min { $0.clash < $1.clash } ?? Found(frame: .zero, spot: Spot(at: 0.5, side: 1, cost: 0), clash: 1)
    }

    /// The middle of the arrow first, then along it, then the other side. A side that was asked for is given up last.
    private static func spots(isAsked: Bool) -> [Spot] {
        let steps = (-7 ... 7).map { CGFloat($0) * 0.045 }
        return [CGFloat(1), -1].flatMap { side in
            steps.map { Spot(at: 0.5 + $0, side: side, cost: abs($0) + (side < 0 ? (isAsked ? 0.9 : 0.19) : 0)) }
        }.sorted { $0.cost < $1.cost }
    }

    // MARK: Places

    /// The box of a label that is as close to the arrow as it may be at that point.
    private func frame(of size: CGSize, for index: Int, at part: CGFloat, side: CGFloat) -> CGRect {
        let route = routed[index].route
        let out = route.direction(at: part * route.length).turnedLeft * side
        let depth = (abs(out.x) * size.width + abs(out.y) * size.height) / 2
        let start = route.point(at: part * route.length) + out * (lines[index].radius + DiagramMetrics.labelGap + depth)
        // Inside a bend, the arrow comes back toward the label.
        return (0 ..< 14).lazy.map { CGRect(middle: start + out * (CGFloat($0) * 3), size: size) }.first {
            route.points.count < 3 || lines[index].separation(from: $0, limit: DiagramMetrics.labelGap) > DiagramMetrics.labelGap - 0.4
        } ?? CGRect(middle: start, size: size)
    }

    /// How deep a box is in the room of other things. Zero when it is clear of all of them.
    private func clash(of box: CGRect, for index: Int, own: [DiagramObstacle], room: CGFloat, avoiding taken: [CGRect]) -> CGFloat {
        let start = own.reduce(0) { $0 + max(0, 3 - $1.separation(from: box, limit: 3)) }
        let others = routed.indices.reduce(start) { sum, other in
            guard other != index else { return sum }
            return (ends[other] + [lines[other]]).reduce(sum) { $0 + max(0, room - $1.separation(from: box, limit: room)) }
        }
        return (boxes + taken).reduce(others) { sum, other in
            // Boxes that overlap count for more, the more they do.
            let overlap = other.intersection(box)
            let depth = overlap.isNull ? 0 : min(overlap.width, overlap.height)
            return sum + max(0, DiagramMetrics.clearance - other.separation(from: box)) + depth
        }
    }

    // MARK: Shapes

    private static func ends(of routed: DiagramRouter.Routed) -> [DiagramObstacle] {
        let (route, kind) = (routed.route, routed.link.map.kind)
        let head = route.points(from: route.length - DiagramMetrics.headsLength(kind), to: route.length)
        let tail = kind == .mono ? route.points(from: 0, to: DiagramMetrics.tailLength) : []
        return [(head, DiagramMetrics.headHalfWidth), (tail, DiagramMetrics.tailHalfWidth)].filter { !$0.0.isEmpty }
            .map { DiagramObstacle($0.0, radius: $0.1) }
    }
}
