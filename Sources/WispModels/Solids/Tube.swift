import Foundation
import simd

/// Something round and thin along a line: a spring, a nerve, a wire.
struct Tube {
    var line: [Place]
    /// At each point of the line.
    var radii: [Float]
    var steps = 14
    /// How thick it is compared to how wide, and which way it is wide at its start. A band is 0.3 or so.
    var flatness: Float = 1
    var wide: Place?

    var mesh: Mesh {
        guard line.count > 1 else { return Mesh() }
        let ways = line.indices.map { simd_normalize(line[min($0 + 1, line.count - 1)] - line[max($0 - 1, 0)]) }
        var side = wide ?? Self.across(ways[0]), length: Float = 0, corners: [Mesh.Corner] = []
        for at in line.indices {
            // Carried along without a twist.
            side = simd_normalize(side - ways[at] * simd_dot(side, ways[at]))
            if at > 0 { length += simd_distance(line[at - 1], line[at]) }
            let other = simd_cross(ways[at], side)
            corners += (0 ..< steps).map { step in
                let angle = Float(step) / Float(steps) * 2 * .pi, reach = side * cos(angle) + other * sin(angle) * flatness
                return Mesh.Corner(place: line[at] + reach * radii[at], normal: simd_normalize(side * cos(angle) * flatness + other * sin(angle)), hatch: flatness < 1 ? cos(angle) * radii[at] : length)
            }
        }
        let faces = (1 ..< line.count).flatMap { at in
            (0 ..< steps).flatMap { step -> [SIMD3<UInt32>] in
                let (low, high, next) = ((at - 1) * steps, at * steps, (step + 1) % steps)
                let (a, b, c, d) = (UInt32(low + step), UInt32(low + next), UInt32(high + next), UInt32(high + step))
                return [SIMD3(a, b, c), SIMD3(a, c, d)]
            }
        }
        return Mesh(corners: corners, faces: faces, creases: [rim(corners, 0, -ways[0]), rim(corners, line.count - 1, ways[line.count - 1])])
            + end(corners, 0, -ways[0]) + end(corners, line.count - 1, ways[line.count - 1])
    }

    private func rim(_ corners: [Mesh.Corner], _ at: Int, _ way: Place) -> Crease {
        let ring = corners[at * steps ..< (at + 1) * steps]
        return Crease(points: ring.map(\.place), left: ring.map(\.normal), right: ring.map { _ in way }, isClosed: true)
    }

    private func end(_ corners: [Mesh.Corner], _ at: Int, _ way: Place) -> Mesh {
        let ring = corners[at * steps ..< (at + 1) * steps].map { Mesh.Corner(place: $0.place, normal: way, hatch: ($0.place.x + $0.place.y) * 0.7071) }
        let faces = (2 ..< steps).map { at == 0 ? SIMD3<UInt32>(0, UInt32($0), UInt32($0 - 1)) : SIMD3<UInt32>(0, UInt32($0 - 1), UInt32($0)) }
        return Mesh(corners: ring, faces: faces)
    }

    private static func across(_ way: Place) -> Place {
        let other = abs(way.y) < 0.9 ? Place(0, 1, 0) : Place(1, 0, 0)
        return simd_normalize(simd_cross(other, way))
    }
}
