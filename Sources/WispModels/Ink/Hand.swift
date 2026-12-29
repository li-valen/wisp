import simd

/// The small ways in which a hand is not a machine. They belong to places of the model, so nothing trembles while it turns.
enum Hand {
    /// From -1 to 1, and smooth, about once up and down for each unit.
    static func drift(_ place: Place, _ seed: UInt32) -> Float {
        let cell = floor(place), rest = place - cell
        let soft = rest * rest * (Place(repeating: 3) - rest * 2)
        let (x, y, z) = (Int32(cell.x), Int32(cell.y), Int32(cell.z))
        func at(_ dx: Int32, _ dy: Int32, _ dz: Int32) -> Float { chance(x &+ dx, y &+ dy, z &+ dz, seed) }
        func mix(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * t }
        let low = mix(mix(at(0, 0, 0), at(1, 0, 0), soft.x), mix(at(0, 1, 0), at(1, 1, 0), soft.x), soft.y)
        let high = mix(mix(at(0, 0, 1), at(1, 0, 1), soft.x), mix(at(0, 1, 1), at(1, 1, 1), soft.x), soft.y)
        return mix(low, high, soft.z)
    }

    private static func chance(_ x: Int32, _ y: Int32, _ z: Int32, _ seed: UInt32) -> Float {
        var hash = UInt32(bitPattern: x) &* 374_761_393 &+ UInt32(bitPattern: y) &* 668_265_263 &+ UInt32(bitPattern: z) &* 2_147_483_647 &+ seed &* 1_274_126_177
        hash = (hash ^ (hash >> 13)) &* 1_103_515_245
        hash ^= hash >> 16
        return Float(hash & 0xFFFF) / 32_767.5 - 1
    }
}
