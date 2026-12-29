import simd

/// Cuts a flat shape into triangles by clipping off its ears.
enum Triangulation {
    /// - Parameters:
    ///   - outline: Counterclockwise.
    ///   - holes: Clockwise. Each lies inside the outline and touches nothing.
    /// - Returns: The corners, which are those of the outline and then of the holes, three for each triangle and counterclockwise.
    static func triangles(_ outline: [SIMD2<Float>], holes: [[SIMD2<Float>]] = []) -> [SIMD3<UInt32>] {
        let all = outline + holes.flatMap { $0 }
        var starts: [Int] = [], next = outline.count
        for hole in holes {
            starts.append(next)
            next += hole.count
        }
        let rings = zip(starts, holes).map { start, hole in Array(start ..< start + hole.count) }
        return clipped(bridged(Array(outline.indices), rings, all), all)
    }

    static func area(_ ring: [SIMD2<Float>]) -> Float {
        ring.indices.reduce(0) { $0 + cross(ring[$1], ring[($1 + 1) % ring.count]) } / 2
    }

    private static func cross(_ a: SIMD2<Float>, _ b: SIMD2<Float>) -> Float { a.x * b.y - a.y * b.x }
    private static func turn(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ c: SIMD2<Float>) -> Float { cross(b - a, c - a) }

    /// One line around everything: a hole is joined to the outline by a cut there and back.
    private static func bridged(_ outline: [Int], _ holes: [[Int]], _ all: [SIMD2<Float>]) -> [Int] {
        let ordered = holes.sorted { a, b in (a.map { all[$0].x }.max() ?? 0) > (b.map { all[$0].x }.max() ?? 0) }
        return ordered.reduce(outline) { ring, hole in
            guard let first = hole.indices.max(by: { all[hole[$0]].x < all[hole[$1]].x }) else { return ring }
            let from = all[hole[first]]
            let near = ring.indices.sorted { simd_distance_squared(all[ring[$0]], from) < simd_distance_squared(all[ring[$1]], from) }
            guard let bridge = near.first(where: { isFree(from, all[ring[$0]], ring, all) && isFree(from, all[ring[$0]], hole, all) }) else { return ring }
            let around = (0 ... hole.count).map { hole[(first + $0) % hole.count] }
            return ring[...bridge] + around + ring[bridge...]
        }
    }

    /// Whether the way between two corners crosses no side of a ring and none of its corners.
    private static func isFree(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ ring: [Int], _ all: [SIMD2<Float>]) -> Bool {
        !ring.indices.contains { index in
            let (c, d) = (all[ring[index]], all[ring[(index + 1) % ring.count]])
            if c != a, c != b, abs(turn(a, b, c)) < 1e-9, simd_dot(c - a, c - b) < 0 { return true }
            if c == a || c == b || d == a || d == b { return false }
            return turn(a, b, c) * turn(a, b, d) < 0 && turn(c, d, a) * turn(c, d, b) < 0
        }
    }

    private static func clipped(_ ring: [Int], _ all: [SIMD2<Float>]) -> [SIMD3<UInt32>] {
        var (ring, triangles) = (ring, [SIMD3<UInt32>]())
        while ring.count > 3 {
            let ear = ring.indices.first { isEar($0, ring, all, strictly: true) } ?? ring.indices.first { isEar($0, ring, all, strictly: false) } ?? 0
            let (before, after) = ((ear + ring.count - 1) % ring.count, (ear + 1) % ring.count)
            if turn(all[ring[before]], all[ring[ear]], all[ring[after]]) > 0 {
                triangles.append(SIMD3(UInt32(ring[before]), UInt32(ring[ear]), UInt32(ring[after])))
            }
            ring.remove(at: ear)
        }
        return ring.count == 3 ? triangles + [SIMD3(UInt32(ring[0]), UInt32(ring[1]), UInt32(ring[2]))] : triangles
    }

    private static func isEar(_ index: Int, _ ring: [Int], _ all: [SIMD2<Float>], strictly: Bool) -> Bool {
        let (a, b, c) = (all[ring[(index + ring.count - 1) % ring.count]], all[ring[index]], all[ring[(index + 1) % ring.count]])
        let size = turn(a, b, c)
        guard strictly ? size > 1e-9 : size >= -1e-9 else { return false }
        return !ring.contains { other in
            let point = all[other]
            guard point != a, point != b, point != c else { return false }
            return turn(a, b, point) >= 0 && turn(b, c, point) >= 0 && turn(c, a, point) >= 0
        }
    }
}
