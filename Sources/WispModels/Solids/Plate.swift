import Foundation
import simd

/// A flat shape with a thickness: a key, the wall of a box, half of a housing. It lies in the xy plane and goes back from z = 0.
struct Plate {
    /// Counterclockwise.
    var outline: [SIMD2<Float>]
    var holes: [[SIMD2<Float>]] = []
    var thickness: Float
    /// Its front is where something was cut open.
    var isCut = false
    /// Which of its flat sides are there. One that lies against another solid of the same shape is no edge of anything.
    var sides = Sides.both

    enum Sides { case both, front, back }

    var mesh: Mesh {
        let outer = Triangulation.area(outline) > 0 ? outline : outline.reversed()
        let inner = holes.map { Triangulation.area($0) < 0 ? $0 : $0.reversed() }
        let triangles = Triangulation.triangles(outer, holes: inner), points = outer + inner.flatMap { $0 }
        let front = points.map { Mesh.Corner(place: Place($0, 0), normal: Place(0, 0, 1), hatch: ($0.x + $0.y) * 0.7071, cut: isCut ? 1 : 0) }
        let back = points.map { Mesh.Corner(place: Place($0, -thickness), normal: Place(0, 0, -1), hatch: ($0.x - $0.y) * 0.7071) }
        let faces = (sides == .back ? Mesh() : Mesh(corners: front, faces: triangles))
            + (sides == .front ? Mesh() : Mesh(corners: back, faces: triangles.map { SIMD3($0.x, $0.z, $0.y) }))
        return ([outer] + inner).reduce(faces) { $0 + wall(around: $1) }
    }

    /// The sides, which are smooth between two corners of the outline, and all the edges.
    private func wall(around ring: [SIMD2<Float>]) -> Mesh {
        let pieces = Outline.pieces(of: ring).map { piece in piece.map { ring[$0] } }, sides = pieces.map(Self.normals)
        return pieces.indices.reduce(Mesh()) { mesh, number in
            let (points, normals) = (pieces[number], sides[number]), beside = sides[(number + pieces.count - 1) % pieces.count].last
            let corners = zip(points, normals).flatMap { point, normal in
                [Mesh.Corner(place: Place(point, 0), normal: normal, hatch: 0), Mesh.Corner(place: Place(point, -thickness), normal: normal, hatch: thickness)]
            }
            let faces = (1 ..< points.count).flatMap { at -> [SIMD3<UInt32>] in
                let (a, b) = (UInt32(at * 2 - 2), UInt32(at * 2))
                return [SIMD3(a, a + 1, b + 1), SIMD3(a, b + 1, b)]
            }
            return mesh + Mesh(corners: corners, faces: faces, creases: edges(of: points, normals, beside: beside))
        }
    }

    private static func normals(of points: [SIMD2<Float>]) -> [Place] {
        let isRound = points.first == points.last, last = points.count - 1
        return points.indices.map { at -> Place in
            let before = at > 0 ? points[at - 1] : isRound ? points[last - 1] : points[at], after = at < last ? points[at + 1] : isRound ? points[1] : points[at]
            let way = simd_normalize(after - before)
            return Place(way.y, -way.x, 0)
        }
    }

    private func edges(of points: [SIMD2<Float>], _ normals: [Place], beside: Place?) -> [Crease] {
        let isRound = points.first == points.last
        let last = isRound ? points.count - 1 : points.count, up = Place(0, 0, 1)
        let rims = [(Float(0), up), (-thickness, -up)].filter { sides == .both || ($0.0 == 0) == (sides == .front) }.map { height, side in
            Crease(points: points[..<last].map { Place($0, height) }, left: Array(normals[..<last]), right: Array(repeating: side, count: last), isClosed: isRound)
        }
        guard !isRound, let point = points.first, let normal = normals.first, let beside else { return rims }
        return rims + [Crease(points: [Place(point, 0), Place(point, -thickness)], left: [normal, normal], right: [beside, beside])]
    }
}
