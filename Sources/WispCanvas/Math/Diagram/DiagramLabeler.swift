import CoreGraphics

/// Finds a place for the label of every arrow, clear of all arrows, objects and other labels.
struct DiagramLabeler {
    struct Placed {
        let label: CGRect?
        let sign: CGRect?
        /// False when the best place there was still touches something.
        let isClear: Bool
    }

    private struct Spot {
        /// Where along the arrow, from 0 to 1.
        let at: CGFloat
        /// 1 for the side the label should be on, -1 for the other one.
        let side: CGFloat
        /// How much further than usual from the arrow.
        var away: CGFloat = 0
        let cost: CGFloat
    }

    private struct Found {
        let frame: CGRect
        let spot: Spot
        let clash: CGFloat
    }

    let routed: [DiagramRouter.Routed]
    let boxes: [CGRect]
    /// Whether a label may be some way off its arrow when there is no place next to it. For when more room did not help.
    let mayStray: Bool
    private let lines: [DiagramObstacle]
    /// Heads and tails, which are wider than the line.
    private let ends: [[DiagramObstacle]]
    /// The line of every arrow with its ends.
    private let arrows: [[DiagramObstacle]]

    init(routed: [DiagramRouter.Routed], boxes: [CGRect], mayStray: Bool = false) {
        self.routed = routed
        self.mayStray = mayStray
        self.boxes = boxes
        let lines = routed.map { DiagramObstacle($0.route.points, radius: DiagramMetrics.halfWidth($0.link.map.kind)) }
        let ends = routed.map(Self.ends)
        (self.lines, self.ends, arrows) = (lines, ends, zip(ends, lines).map { $0 + [$1] })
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
            let sign = link.sign.map { find(CGSize(width: $0.width, height: $0.height), for: index, side: side, gap: DiagramMetrics.signGap, avoiding: taken) }
            result.places.append(Placed(label: label?.frame, sign: sign?.frame, isClear: (label?.clash ?? 0) + (sign?.clash ?? 0) == 0))
            result.taken = taken + (sign.map { [$0.frame] } ?? [])
        }.places
    }

    // MARK: Search

    private func find(_ size: CGSize, for index: Int, side: CGFloat, gap: CGFloat = DiagramMetrics.labelGap, avoiding taken: [CGRect]) -> Found {
        let (link, own) = (routed[index].link, ends[index] + [lines[index]])
        let isConnecting = link.path == .connecting
        let crossed = isConnecting ? crossed(by: index) : []
        // Lazy, since the first place or the second is free nearly always.
        let places = Self.spots(isAsked: link.map.side != nil, isDense: isConnecting, mayStray: mayStray).lazy.map { spot in
            (spot: spot, frame: frame(of: size, for: index, at: spot.at, side: side * spot.side, gap: gap + spot.away))
        }
        func isFree(_ box: CGRect, _ room: CGFloat) -> Bool { clash(of: box, for: index, own: own, room: room, avoiding: taken) == 0 }
        // In the middle of a free stretch between two maps that it crosses.
        for room in isConnecting ? DiagramMetrics.crossingComfort : [] {
            let open = places.first { place in
                place.spot.side > 0 && isFree(place.frame, DiagramMetrics.clearance) && taken.allSatisfy { $0.separation(from: place.frame) >= room / 2 }
                    && crossed.allSatisfy { lines[$0].separation(from: place.frame, limit: room) >= room }
            }
            if let open { return Found(frame: open.frame, spot: open.spot, clash: 0) }
        }
        // With ample room on the side it belongs to, or else with just enough on either.
        for room in [DiagramMetrics.comfort, DiagramMetrics.clearance] {
            let open = places.first { ($0.spot.side > 0 || room == DiagramMetrics.clearance) && isFree($0.frame, room) }
            if let open { return Found(frame: open.frame, spot: open.spot, clash: 0) }
        }
        let clashes = places.map { place in
            let clash = clash(of: place.frame, for: index, own: own, room: DiagramMetrics.clearance, avoiding: taken)
            return Found(frame: place.frame, spot: place.spot, clash: clash)
        }
        return clashes.min { $0.clash < $1.clash } ?? Found(frame: .zero, spot: Spot(at: 0.5, side: 1, cost: 0), clash: 1)
    }

    /// The middle of the arrow first, then along it, then the other side. A side that was asked for is given up last.
    private static func spots(isAsked: Bool, isDense: Bool, mayStray: Bool) -> [Spot] {
        let steps = isDense ? (-21 ... 21).map { CGFloat($0) * 0.015 } : (-7 ... 7).map { CGFloat($0) * 0.045 }
        let near = [CGFloat(1), -1].flatMap { side in
            steps.map { Spot(at: 0.5 + $0, side: side, cost: abs($0) + (side < 0 ? (isAsked ? 0.9 : 0.19) : 0)) }
        }
        let far = mayStray ? DiagramMetrics.straying.flatMap { away in near.map { Spot(at: $0.at, side: $0.side, away: away, cost: $0.cost + away) } } : []
        return (near + far).sorted { $0.cost < $1.cost }
    }

    /// The arrows that cross this one.
    private func crossed(by index: Int) -> [Int] {
        let route = routed[index].route
        let samples = stride(from: 0, through: route.length, by: 2).map(route.point)
        return lines.indices.filter { other in other != index && samples.contains { lines[other].separation(from: $0) < 1 } }
    }

    // MARK: Places

    /// The box of a label that is as close to the arrow as it may be at that point.
    private func frame(of size: CGSize, for index: Int, at part: CGFloat, side: CGFloat, gap: CGFloat) -> CGRect {
        let route = routed[index].route
        let out = route.direction(at: part * route.length).turnedLeft * side
        let depth = (abs(out.x) * size.width + abs(out.y) * size.height) / 2
        let start = route.point(at: part * route.length) + out * (lines[index].radius + gap + depth)
        // Inside a bend, the arrow comes back toward the label.
        return (0 ..< 14).lazy.map { CGRect(middle: start + out * (CGFloat($0) * 3), size: size) }.first {
            route.points.count < 3 || lines[index].separation(from: $0, limit: gap) > gap - 0.4
        } ?? CGRect(middle: start, size: size)
    }

    /// How deep a box is in the room of other things. Zero when it is clear of all of them.
    private func clash(
        of box: CGRect, for index: Int, own: [DiagramObstacle], room: CGFloat, avoiding taken: [CGRect]
    ) -> CGFloat {
        let start = own.reduce(0) { $0 + max(0, 3 - $1.separation(from: box, limit: 3)) }
        let others = routed.indices.reduce(start) { sum, other in
            guard other != index else { return sum }
            return arrows[other].reduce(sum) { $0 + max(0, room - $1.separation(from: box, limit: room)) }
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
