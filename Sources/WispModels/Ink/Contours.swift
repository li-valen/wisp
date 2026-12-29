import simd

/// Where a round surface turns away from the eye. A hand draws a line there, and it goes along as the model turns.
struct Contours: Sendable {
    private let places: [Place], normals: [Place], weights: [Float]
    private let faces: [SIMD3<UInt32>]
    /// The face on the other side of each of its three edges, or -1.
    private let beside: [SIMD3<Int32>]

    struct Line {
        var points: [Place]
        var normals: [Place]
        var weight: Float = 1
        let isClosed: Bool
    }

    init(_ mesh: Mesh) {
        // A flat face never turns away in its middle.
        let round = mesh.faces.filter { face in
            let (a, b, c) = (mesh.corners[Int(face.x)].normal, mesh.corners[Int(face.y)].normal, mesh.corners[Int(face.z)].normal)
            return simd_distance_squared(a, b) + simd_distance_squared(b, c) > 1e-8
        }
        (places, normals, weights, faces) = (mesh.corners.map(\.place), mesh.corners.map(\.normal), mesh.corners.map(\.weight), round)
        beside = Self.neighbors(of: round)
    }

    private static func neighbors(of faces: [SIMD3<UInt32>]) -> [SIMD3<Int32>] {
        var known: [SIMD2<UInt32>: (face: Int, side: Int)] = [:]
        var beside = [SIMD3<Int32>](repeating: SIMD3(repeating: -1), count: faces.count)
        for face in faces.indices {
            for side in 0 ..< 3 {
                let (a, b) = (faces[face][side], faces[face][(side + 1) % 3]), edge = SIMD2(min(a, b), max(a, b))
                if let other = known[edge] {
                    beside[face][side] = Int32(other.face)
                    beside[other.face][other.side] = Int32(face)
                } else {
                    known[edge] = (face, side)
                }
            }
        }
        return beside
    }

    /// - Parameter eye: In the space of the mesh.
    func lines(from eye: Place) -> [Line] {
        let facing = places.indices.map { simd_dot(normals[$0], eye - places[$0]) }
        var isOpen = faces.map { face in
            let (a, b, c) = (facing[Int(face.x)] > 0, facing[Int(face.y)] > 0, facing[Int(face.z)] > 0)
            return a != b || b != c
        }
        var lines: [Line] = []
        // First those that begin at an edge of the surface, and then the ones that come back to where they began.
        for isAtEdge in [true, false] {
            for face in faces.indices where isOpen[face] {
                let sides = crossed(face, facing)
                guard let start = isAtEdge ? sides.first(where: { beside[face][$0] < 0 }) : sides.first else { continue }
                lines.append(follow(from: face, in: start, facing, &isOpen, isClosed: !isAtEdge))
            }
        }
        return lines.filter { $0.points.count > 1 }
    }

    private func crossed(_ face: Int, _ facing: [Float]) -> [Int] {
        (0 ..< 3).filter { (facing[Int(faces[face][$0])] > 0) != (facing[Int(faces[face][($0 + 1) % 3])] > 0) }
    }

    private func follow(from first: Int, in start: Int, _ facing: [Float], _ isOpen: inout [Bool], isClosed: Bool) -> Line {
        var line = Line(points: [], normals: [], weight: weights[Int(faces[first].x)], isClosed: isClosed), face = first, entry = start
        add(face, entry, facing, to: &line)
        while isOpen[face], let exit = crossed(face, facing).first(where: { $0 != entry }) {
            isOpen[face] = false
            let next = Int(beside[face][exit])
            if next == first, isClosed { break }
            add(face, exit, facing, to: &line)
            guard next >= 0, isOpen[next] else { break }
            let (a, b) = (faces[face][exit], faces[face][(exit + 1) % 3])
            guard let side = (0 ..< 3).first(where: { Set([faces[next][$0], faces[next][($0 + 1) % 3]]) == Set([a, b]) }) else { break }
            (face, entry) = (next, side)
        }
        return line
    }

    private func add(_ face: Int, _ side: Int, _ facing: [Float], to line: inout Line) {
        let (a, b) = (Int(faces[face][side]), Int(faces[face][(side + 1) % 3]))
        let part = facing[a] / (facing[a] - facing[b])
        line.points.append(places[a] + (places[b] - places[a]) * part)
        line.normals.append(simd_normalize(normals[a] + (normals[b] - normals[a]) * part))
    }
}
