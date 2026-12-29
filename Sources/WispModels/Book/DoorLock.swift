import simd

/// A pin tumbler lock, cut open along the middle of its pins. With the key in, all of its pins end on one line. The handle `key` pulls it out, and springs push them down.
extension ModelBook {
    public static let doorLock = Model(
        "Door lock", seenFrom: Viewpoint(yaw: -24, pitch: 17), ground: LockShape.low - 0.02, zoom: 0.97, handles: ["key"],
        parts: [housing, plug] + (0 ..< LockShape.pins.count).flatMap { [keyPin($0), driver($0), spring($0)] } + [cam, key]
    )

    private typealias Shape = LockShape

    // MARK: - What stands still

    private static var housing: ModelPart {
        // The half behind the cut: a round body, and the tower above it with a bore for each pin.
        let bores = Shape.pins.indices.flatMap { index -> [SIMD2<Float>] in
            let (left, right) = (Shape.place(index) - Shape.bore, Shape.place(index) + Shape.bore)
            return [SIMD2(left, 0.99), SIMD2(left, Shape.roof), SIMD2(right, Shape.roof), SIMD2(right, 0.99)]
        }
        let tower = [SIMD2<Float>(0, 0.99)] + bores + [SIMD2(Shape.length, 0.99), SIMD2(Shape.length, Shape.top), SIMD2(0, Shape.top)]
        let shell = Solid.turned(
            [SIMD2(1, 0), SIMD2(Shape.body, 0), SIMD2(Shape.body, Shape.length), SIMD2(1, Shape.length)], isClosed: true, arc: Shape.behind, from: .zero, along: Place(1, 0, 0)
        )
        let walls = Shape.pins.indices.map { index in
            Solid.turned([SIMD2(Shape.bore, 0), SIMD2(Shape.bore, Shape.roof - 0.9)].reversed(), arc: Shape.halfAround, from: Place(Shape.place(index), 0.9, 0), along: Place(0, 1, 0)).finer(0)
        }
        let whole = [tower[0]] + tower.suffix(3)
        return ModelPart("housing", "housing", .paper, apart: Place(0, 0.5, -1.6), [.block(tower, backed: whole, depth: Shape.depth, thickness: 0.58, isCut: true), shell] + walls)
    }

    // MARK: - What turns

    private static var plug: ModelPart {
        let (front, back, end) = (Float(-0.32), Shape.length, Float(5.55))
        // Above the keyway stands one block between every two bores.
        let edges = [front] + Shape.pins.indices.flatMap { [Shape.place($0) - Shape.bore, Shape.place($0) + Shape.bore] } + [end]
        let blocks = stride(from: 0, to: edges.count, by: 2).map { at -> Solid in
            let (left, right) = (edges[at], edges[at + 1])
            return .plate([SIMD2(left, Shape.keyway.upperBound), SIMD2(right, Shape.keyway.upperBound), SIMD2(right, 0.97), SIMD2(left, 0.97)], thickness: Shape.slot, isCut: true)
        }
        let foot = Solid.plate([
            SIMD2(front, -1), SIMD2(back, -1), SIMD2(back, 0.97), SIMD2(end, 0.97), SIMD2(end, Shape.keyway.lowerBound), SIMD2(front, Shape.keyway.lowerBound),
        ], thickness: Shape.slot, isCut: true)
        let half = Solid.plate(Solid.arc(radius: 0.965, from: 110.6, to: 249.4), thickness: back - front)
            .placed(by: Placement.turned(-90, around: Place(0, 1, 0)).then(.shifted(Place(front, 0, 0))))
        // It stands out a little from the housing, so that there is one line between the two.
        return ModelPart("plug", "plug", .apricot, apart: Place(0, -0.7, 0), (blocks + [foot]).map { $0.shifted(Place(0, 0, 0.05)) } + [half])
    }

    private static var cam: ModelPart {
        ModelPart("cam", "cam", .lilac, apart: Place(1.6, -0.7, 0), [
            .plate(Solid.arc(radius: 0.72, from: -60, to: 240) + [SIMD2(-0.3, -1.9), SIMD2(-0.18, -2.05), SIMD2(0.18, -2.05), SIMD2(0.3, -1.9)], thickness: 0.34)
                .placed(by: Placement.turned(90, around: Place(0, 1, 0)).then(.shifted(Place(Shape.length + 0.4, 0, -0.1)))),
        ])
    }

    // MARK: - Pins

    private static func keyPin(_ index: Int) -> ModelPart {
        let height = Shape.pins[index], x = Shape.place(index)
        return ModelPart("pin\(index + 1)", "key pins", .coral, apart: Place(0, 0.35, 1.3), moves: { Shape.lift(index, $0["key"]) }, [
            .turned([SIMD2(0, 0), SIMD2(0.07, 0.01), SIMD2(Shape.pin, 0.17), SIMD2(Shape.pin, height - 0.03), SIMD2(Shape.pin - 0.03, height), SIMD2(0, height)], from: Place(x, 0.985 - height, 0), along: Place(0, 1, 0)).finer(0.75),
        ])
    }

    private static func driver(_ index: Int) -> ModelPart {
        let x = Shape.place(index), height = Shape.driver
        return ModelPart("driver\(index + 1)", "driver pins", .sage, apart: Place(0, 1.05, 1.3), moves: { Shape.lift(index, $0["key"]) }, [
            .turned([SIMD2(0, 0), SIMD2(Shape.pin - 0.03, 0), SIMD2(Shape.pin, 0.03), SIMD2(Shape.pin, height - 0.03), SIMD2(Shape.pin - 0.03, height), SIMD2(0, height)], from: Place(x, 1.0, 0), along: Place(0, 1, 0)).finer(0.75),
        ])
    }

    private static func spring(_ index: Int) -> ModelPart {
        let x = Shape.place(index)
        return ModelPart("spring\(index + 1)", "springs", .paper, apart: Place(0, 1.75, 1.3), moves: { Shape.lift(index, $0["key"]) }, [
            .spring(Place(x, 1.02 + Shape.driver, 0), Place(x, Shape.roof - 0.02, 0), radius: 0.17, wire: 0.03, turns: 5).finer(0.42),
        ])
    }

    // MARK: - The key

    private static var key: ModelPart {
        let bow = Solid.arc(radius: 0.92, from: 32, to: 328, around: SIMD2(-1.9, -0.12))
        let shoulder: [SIMD2<Float>] = [SIMD2(-1.2, -0.62), SIMD2(-0.55, -0.7), SIMD2(5.0, -0.7), SIMD2(5.42, -0.32)]
        let blade = shoulder + Shape.cuts.reversed() + [SIMD2(-0.55, 0.42), SIMD2(-0.62, 0.52), SIMD2(-1.05, 0.52)]
        return ModelPart("key", "key", .apricot, apart: Place(-2.4, 0, 0.9), moves: { .shifted(Place(-$0["key"] * Shape.travel, 0, 0)) }, [
            .plate(Array(blade) + bow, holes: [Solid.circle(0.26, around: SIMD2(-2.35, -0.12)).reversed()], thickness: 0.2).shifted(Place(0, 0, 0.1)),
        ])
    }
}

/// The measures of the lock. The round body has a radius of about 1, and lies along the x axis.
enum LockShape {
    static let length: Float = 6, body: Float = 1.62, top: Float = 3.7, roof: Float = 3.4, low: Float = -2.05
    static let depth: Float = 0.42, slot: Float = 0.34
    static let bore: Float = 0.27, pin: Float = 0.24, driver: Float = 0.95
    static let keyway: ClosedRange<Float> = -0.74 ... 0.4
    static let travel: Float = 6.6
    /// How low the tip of a pin hangs without a key.
    static let hanging: Float = -0.42
    /// How long each key pin is. The key is cut to fit.
    static let pins: [Float] = [1.12, 0.86, 1.24, 0.98, 1.3]

    static func place(_ index: Int) -> Float { 0.95 + Float(index) * 0.98 }

    /// The half of a round thing along x that lies behind the cut, up to where the tower stands, and that of one around an upright axis.
    static let behind: ClosedRange<Float> = -90 ... 72, halfAround: ClosedRange<Float> = 0 ... 180

    /// The upper edge of the blade, from its shoulder to the tip, with the key all the way in.
    static let cuts: [SIMD2<Float>] = pins.indices.flatMap { index -> [SIMD2<Float>] in
        let (x, depth) = (place(index), 0.985 - pins[index]), rise = 0.36 - depth, slope = min(0.36, rise * 0.8)
        return [SIMD2(x - 0.11 - slope, 0.36), SIMD2(x - 0.11, depth), SIMD2(x + 0.11, depth), SIMD2(x + 0.11 + slope, 0.36)]
    }

    /// How far a pin stands above where it is with the key in, for a key that is pulled out so far. Without one it hangs down into the keyway.
    static func lift(_ index: Int, _ key: Float) -> Placement {
        let x = place(index) + key * travel, rest = hanging - (0.985 - pins[index])
        return .shifted(Place(0, max(height(at: x) - (0.985 - pins[index]), rest), 0))
    }

    /// How high the blade is at a place along it.
    private static func height(at x: Float) -> Float {
        let line = [SIMD2<Float>(-0.55, 0.42)] + cuts + [SIMD2(5.42, -0.32), SIMD2(5.421, -2)]
        guard x < 5.42 else { return -2 }
        guard let next = line.firstIndex(where: { $0.x >= x }), next > 0 else { return line[0].y }
        let (a, b) = (line[next - 1], line[next])
        return a.y + (b.y - a.y) * (x - a.x) / max(b.x - a.x, 1e-6)
    }
}
