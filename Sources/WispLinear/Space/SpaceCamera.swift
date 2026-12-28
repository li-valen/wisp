import CoreGraphics
import Foundation
import simd

/// Where one stands: how far around the upright axis, and how far above the floor. In radians.
struct Lookout: Equatable, Sendable {
    let around: Double, above: Double

    static let usual = Lookout(degrees: 27, 23)
    private static let others = [
        Lookout(degrees: 38, 23), Lookout(degrees: 50, 23), Lookout(degrees: 14, 20), Lookout(degrees: 32, 32), Lookout(degrees: 45, 32), Lookout(degrees: 60, 26),
        Lookout(degrees: 18, 34), Lookout(degrees: -30, 23), Lookout(degrees: 75, 23), Lookout(degrees: -20, 34), Lookout(degrees: 5, 28), Lookout(degrees: 70, 12), Lookout(degrees: -10, 20),
    ]

    init(degrees around: Double, _ above: Double) { (self.around, self.above) = (around * .pi / 180, above * .pi / 180) }

    /// From the paper to whoever looks at it.
    var toward: Place3 { Place3(cos(above) * cos(around), cos(above) * sin(around), sin(above)) }

    /// The usual place, unless a plane would be seen from its edge, a vector from its tip, or two of them would lie on each other. What somebody has written
    /// down counts more than the sides of the cube.
    /// - Parameter arrows: Everything that has a tip, the vectors among it.
    static func best(planes normals: [Place3], vectors: [Place3], arrows: [Place3], faces: [Place3]) -> Lookout {
        func flat(_ normals: [Place3], _ place: Lookout) -> Double { normals.map { abs(simd_dot(simd_normalize($0), place.toward)) }.min() ?? 1 }
        func worth(_ place: Lookout) -> Double {
            let long = vectors.map { simd_length(simd_cross(simd_normalize($0), place.toward)) }.min() ?? 1
            return min(0.6, flat(normals, place)) + min(0.62, long) + 0.6 * min(0.3, flat(faces, place)) + 0.8 * min(0.25, apart(vectors, arrows, place))
        }
        return ([usual] + others).enumerated().max { worth($0.element) - Double($0.offset) * 0.008 < worth($1.element) - Double($1.offset) * 0.008 }?.element ?? usual
    }

    /// How far the vectors point away from all other arrows, as they are seen. As the sine of the angle between them.
    private static func apart(_ vectors: [Place3], _ arrows: [Place3], _ place: Lookout) -> Double {
        let camera = SpaceCamera(place)
        func way(_ vector: Place3) -> SIMD2<Double> { SIMD2(simd_dot(camera.right, vector), simd_dot(camera.up, vector)) }
        let pairs = vectors.enumerated().flatMap { index, vector in
            arrows.filter { simd_length(simd_cross($0, vector)) > 1e-9 }.map { (way(vector), way($0)) }
        }
        return pairs.map { first, second in
            guard simd_dot(first, second) > 0 else { return 1 }
            return abs(first.x * second.y - first.y * second.x) / max(simd_length(first) * simd_length(second), 1e-9)
        }.min() ?? 1
    }
}

/// How space is seen: without anything getting smaller far away, so that lines beside each other stay so.
struct SpaceCamera: Equatable, Sendable {

    let right: Place3, up: Place3
    /// From the paper to whoever looks at it.
    let toward: Place3
    let scale: Double
    /// Where the origin is on the paper.
    let origin: CGPoint

    /// `turn` is how far space has been turned, counterclockwise from above.
    init(_ lookout: Lookout, turn: Double = 0, scale: Double = 1, origin: CGPoint = .zero) {
        let (around, above) = (lookout.around - turn, lookout.above)
        right = Place3(-sin(around), cos(around), 0)
        up = Place3(-sin(above) * cos(around), -sin(above) * sin(around), cos(above))
        toward = Place3(cos(above) * cos(around), cos(above) * sin(around), sin(above))
        (self.scale, self.origin) = (scale, origin)
    }

    func point(_ place: Place3) -> CGPoint {
        CGPoint(x: origin.x + simd_dot(right, place) * scale, y: origin.y - simd_dot(up, place) * scale)
    }

    /// Whether something in this direction is in front of a plane through the origin.
    func isInFront(_ place: Place3, ofPlaneAcross normal: Place3) -> Bool { simd_dot(normal, place) * simd_dot(normal, toward) >= -1e-9 }
}

/// Part of a plane through the origin, with the lines of whole steps along two directions on it.
struct SpacePatch: Equatable, Sendable {
    let first: Place3, second: Place3
    /// How far it goes in steps, back and forward. More of it is where the vectors are.
    let low: SIMD2<Double>, high: SIMD2<Double>

    var normal: Place3 { simd_normalize(simd_cross(first, second)) }

    /// Along the two vectors, when that gives squares that one can see. Otherwise along two directions at a right angle.
    init(_ first: Place3, _ second: Place3, holding tips: [Place3]) {
        let (one, two) = (simd_length(first), simd_length(second))
        let angle = acos(max(-1, min(1, simd_dot(first, second) / (one * two))))
        let isClear = angle > 0.75 && angle < .pi - 0.75 && min(one, two) > 0.6 && max(one, two) < 2.6
        let across = simd_normalize(simd_cross(simd_cross(first, second), first))
        (self.first, self.second) = isClear ? (first, second) : (first / one, across)
        let (a, b) = (self.first, self.second)
        let steps = tips.map { Self.steps(to: $0, a, b) }
        low = steps.reduce(SIMD2(repeating: -0.9)) { simd_min($0, $1 - 0.4) }
        high = steps.reduce(SIMD2(repeating: 1.5)) { simd_max($0, $1 + 0.4) }
    }

    /// How many steps of each kind lead to a place on the plane.
    private static func steps(to place: Place3, _ a: Place3, _ b: Place3) -> SIMD2<Double> {
        let (aa, ab, bb) = (simd_dot(a, a), simd_dot(a, b), simd_dot(b, b))
        let (pa, pb) = (simd_dot(place, a), simd_dot(place, b))
        let area = aa * bb - ab * ab
        return SIMD2((pa * bb - pb * ab) / area, (pb * aa - pa * ab) / area)
    }

    func place(_ a: Double, _ b: Double) -> Place3 { first * a + second * b }

    var corners: [Place3] { [place(low.x, low.y), place(high.x, low.y), place(high.x, high.y), place(low.x, high.y)] }

    /// The lines of whole steps.
    var lines: [(Place3, Place3)] {
        func whole(_ low: Double, _ high: Double) -> [Double] { Array(stride(from: low.rounded(.up), through: high.rounded(.down), by: 1)) }
        return whole(low.x, high.x).map { (place($0, low.y), place($0, high.y)) } + whole(low.y, high.y).map { (place(low.x, $0), place(high.x, $0)) }
    }
}

/// Cuts at the floor.
enum Floor {
    /// The part of a flat shape above the floor, or below it.
    static func half(_ ring: [Place3], above: Bool) -> [Place3] {
        func height(_ place: Place3) -> Double { above ? place.z : -place.z }
        return ring.indices.flatMap { index -> [Place3] in
            let (from, to) = (ring[index], ring[(index + 1) % ring.count])
            let (a, b) = (height(from), height(to))
            let crossing = (a >= 0) == (b >= 0) ? [] : [from + (to - from) * (a / (a - b))]
            return (a >= 0 ? [from] : []) + crossing
        }
    }

    static func half(_ line: (Place3, Place3), above: Bool) -> (Place3, Place3)? {
        func height(_ place: Place3) -> Double { above ? place.z : -place.z }
        let (a, b) = (height(line.0), height(line.1))
        // What lies in the floor is above it.
        if abs(a) < 1e-9, abs(b) < 1e-9 { return above ? line : nil }
        if a >= -1e-9, b >= -1e-9 { return line }
        if a <= 1e-9, b <= 1e-9 { return nil }
        let middle = line.0 + (line.1 - line.0) * (a / (a - b))
        return a > 0 ? (line.0, middle) : (middle, line.1)
    }
}
