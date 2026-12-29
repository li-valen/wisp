import Foundation
import simd

/// A line turned around the z axis: rods, cones, balls, rings, vases, and shells that are cut open.
///
/// The line goes up along the outside, so what is right of it is outside. One that begins and ends on the axis, or that is closed, has no hole.
struct Turned {
    /// Distance from the axis, and height.
    var line: [SIMD2<Float>]
    var isClosed = false
    /// In degrees. Less than 360 opens it, with a cut face on both sides.
    var arc: ClosedRange<Float> = 0 ... 360
    /// Steps for a full turn.
    var steps = 72
    /// A corner of the line that turns by more than this is an edge, in degrees.
    var smoothness: Float = 24

    /// A piece of the line without a corner in it.
    private struct Run {
        let points: [SIMD2<Float>]
        let normals: [SIMD2<Float>]
        let lengths: [Float]
        var isFlat: Bool { abs((points.last?.y ?? 0) - (points.first?.y ?? 0)) < 1e-5 && normals.allSatisfy { abs($0.x) < 0.01 } }
    }

    private var isWhole: Bool { arc.upperBound - arc.lowerBound > 359.9 }
    private var angles: [Float] {
        let share = (arc.upperBound - arc.lowerBound) / 360, count = max(3, Int((Float(steps) * share).rounded()))
        return (0 ... count).map { (arc.lowerBound + (arc.upperBound - arc.lowerBound) * Float($0) / Float(count)) * .pi / 180 }
    }

    var mesh: Mesh {
        let runs = runs, angles = angles
        let skin = runs.reduce(Mesh()) { $0 + surface(of: $1, angles) }
        return Mesh(corners: skin.corners, faces: skin.faces, creases: rims(between: runs, angles)) + (isWhole ? Mesh() : cuts(angles))
    }

    private static func normal(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> SIMD2<Float> {
        let way = b - a, length = max(simd_length(way), 1e-9)
        return SIMD2(way.y, -way.x) / length
    }

    private var runs: [Run] {
        let points = isClosed ? line + [line[0]] : line
        let sides = (1 ..< points.count).map { Self.normal(points[$0 - 1], points[$0]) }
        let least = cos(smoothness * .pi / 180)
        var runs: [Run] = [], start = 0, length: Float = 0
        for index in 1 ..< points.count {
            guard index == points.count - 1 || simd_dot(sides[index - 1], sides[index]) < least else { continue }
            let piece = Array(points[start ... index])
            let normals = piece.indices.map { at -> SIMD2<Float> in
                let before = sides[max(start, start + at - 1)], after = sides[min(index - 1, start + at)]
                return simd_normalize(before + after)
            }
            let lengths = piece.indices.reduce(into: [Float]()) { all, at in all.append(at == 0 ? length : all[at - 1] + simd_distance(piece[at - 1], piece[at])) }
            runs.append(Run(points: piece, normals: normals, lengths: lengths))
            (start, length) = (index, lengths.last ?? 0)
        }
        return runs
    }

    private func surface(of run: Run, _ angles: [Float]) -> Mesh {
        let turns = isWhole ? Array(angles.dropLast()) : angles, isFlat = run.isFlat, widest = run.points.map(\.x).max() ?? 1
        let corners = run.points.indices.flatMap { at in
            turns.map { angle -> Mesh.Corner in
                let (point, normal, way) = (run.points[at], run.normals[at], SIMD2(cos(angle), sin(angle)))
                let place = Place(way.x * point.x, way.y * point.x, point.y)
                // Flat ends are shaded straight across, and everything else around its form.
                return Mesh.Corner(place: place, normal: Place(way.x * normal.x, way.y * normal.x, normal.y), hatch: isFlat ? (place.x + place.y) * 0.7071 : run.lengths[at], pen: isFlat ? 1 : min(1, max(0, (point.x / widest - 0.22) * 4)))
            }
        }
        let count = turns.count, spans = isWhole ? count : count - 1
        let faces = (1 ..< run.points.count).flatMap { at in
            (0 ..< spans).flatMap { step -> [SIMD3<UInt32>] in
                let (low, high, next) = ((at - 1) * count, at * count, (step + 1) % count)
                let (a, b, c, d) = (UInt32(low + step), UInt32(low + next), UInt32(high + next), UInt32(high + step))
                return (run.points[at - 1].x > 1e-6 ? [SIMD3(a, b, c)] : []) + (run.points[at].x > 1e-6 ? [SIMD3(a, c, d)] : [])
            }
        }
        return Mesh(corners: corners, faces: faces)
    }

    /// The lines around it: where two runs meet, and at the open ends.
    private func rims(between runs: [Run], _ angles: [Float]) -> [Crease] {
        let turns = isWhole ? Array(angles.dropLast()) : angles
        func around(_ point: SIMD2<Float>, _ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Crease? {
            guard point.x > 1e-5 else { return nil }
            func all(_ value: SIMD2<Float>) -> [Place] { turns.map { Place(cos($0) * value.x, sin($0) * value.x, value.y) } }
            return Crease(points: all(point), left: all(a), right: all(b), isClosed: isWhole)
        }
        let inner = (1 ..< max(runs.count, 1)).compactMap { around(runs[$0].points[0], runs[$0 - 1].normals.last ?? .zero, runs[$0].normals[0]) }
        guard let first = runs.first, let last = runs.last, let start = first.points.first, let end = last.points.last else { return inner }
        let (opening, closing) = (first.normals[0], last.normals.last ?? .zero)
        if isClosed {
            let isCorner = simd_dot(opening, closing) < cos(smoothness * .pi / 180)
            return inner + (isCorner ? [around(start, closing, opening)].compactMap { $0 } : [])
        }
        return inner + [around(start, opening, -opening), around(end, closing, -closing)].compactMap { $0 }
    }

    /// The two faces where it is cut open.
    private func cuts(_ angles: [Float]) -> Mesh {
        guard let first = angles.first, let last = angles.last else { return Mesh() }
        let isShell = !isClosed && ((line.first?.x ?? 0) > 1e-5 || (line.last?.x ?? 0) > 1e-5)
        guard !isShell else { return edges(first) + edges(last) }
        let counter = Triangulation.area(line) > 0 ? line : Array(line.reversed())
        let triangles = Triangulation.triangles(counter)
        return [(first, Float(-1)), (last, 1)].reduce(Mesh()) { mesh, cut in
            let (angle, side) = cut, way = SIMD2(cos(angle), sin(angle)), normal = Place(-way.y, way.x, 0) * side
            let places = counter.map { Place(way.x * $0.x, way.y * $0.x, $0.y) }
            let corners = zip(places, counter).map { Mesh.Corner(place: $0, normal: normal, hatch: ($1.x + $1.y) * 0.7071, cut: 1) }
            // Seen from the front of the first cut the line runs the other way.
            let faces = side < 0 ? triangles : triangles.map { SIMD3($0.x, $0.z, $0.y) }
            return mesh + Mesh(corners: corners, faces: faces, creases: corners.outline(normal, around: counter, at: way))
        }
    }

    /// Nothing is thick here, so the cut is a line.
    private func edges(_ angle: Float) -> Mesh {
        let way = SIMD2(cos(angle), sin(angle))
        let normals = runs.flatMap(\.normals)
        let points = runs.flatMap(\.points).map { Place(way.x * $0.x, way.y * $0.x, $0.y) }
        let sides = normals.map { Place(way.x * $0.x, way.y * $0.x, $0.y) }
        return Mesh(creases: [Crease(points: points, left: sides, right: sides.map { -$0 })])
    }
}

private extension [Mesh.Corner] {
    /// The outline of a cut, in pieces between its corners. Where the axis goes through the solid there is no edge.
    func outline(_ normal: Place, around line: [SIMD2<Float>], at way: SIMD2<Float>) -> [Crease] {
        let places = map(\.place)
        return Outline.pieces(of: line).compactMap { piece in
            guard !piece.contains(where: { line[$0].x < 1e-5 }) || !piece.allSatisfy({ line[$0].x < 1e-5 }) else { return nil }
            let sides = piece.indices.map { at -> Place in
                let (a, b) = (line[piece[Swift.max(at - 1, 0)]], line[piece[Swift.min(at + 1, piece.count - 1)]]), side = simd_normalize(SIMD2(b.y - a.y, a.x - b.x))
                return Place(way.x * side.x, way.y * side.x, side.y)
            }
            return Crease(points: piece.map { places[$0] }, left: sides, right: piece.map { _ in normal })
        }
    }
}

/// A closed line on a flat face.
enum Outline {
    /// Its pieces between two corners, as the numbers of their points. One piece that ends where it began if it has no corner.
    static func pieces(of line: [SIMD2<Float>], smoothness: Float = 24) -> [[Int]] {
        let count = line.count, least = cos(smoothness * .pi / 180)
        let corners = line.indices.filter { at in
            let (a, b, c) = (line[(at + count - 1) % count], line[at], line[(at + 1) % count])
            return simd_dot(simd_normalize(b - a), simd_normalize(c - b)) < least
        }
        guard let first = corners.first else { return [Array(line.indices) + [0]] }
        return corners.indices.map { at in
            let (from, to) = (corners[at], at + 1 < corners.count ? corners[at + 1] : first + count)
            return (from ... to).map { $0 % count }
        }
    }
}
