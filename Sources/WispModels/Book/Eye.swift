import Foundation
import simd

/// An eye with a quarter of its walls cut away, so that one looks past the iris and the lens at what lies behind them. It looks along the x axis.
extension ModelBook {
    public static let eye = Model("Eye", seenFrom: Viewpoint(yaw: 38, pitch: 16), ground: -1.4, zoom: 0.98, parts: [
        sclera, choroid, retina, vessels, cornea, iris, lens, fibers, ciliary, nerve, muscles,
    ])

    private typealias Shape = EyeShape

    // MARK: - The walls

    /// A wall between two distances from the middle. It ends where the cornea begins.
    private static func wall(_ outer: Float, _ inner: Float, to front: Float) -> [SIMD2<Float>] {
        Solid.arc(radius: outer, from: -90, to: 90 - front, steps: 40) + Solid.arc(radius: inner, from: 90 - front, to: -90, steps: 40)
    }

    private static func turned(_ line: [SIMD2<Float>], isClosed: Bool = true) -> Solid {
        .turned(line, isClosed: isClosed, arc: Shape.walls, from: .zero, along: Place(1, 0, 0))
    }

    private static var sclera: ModelPart { ModelPart("sclera", "sclera", .paper, apart: Place(-0.7, 0, 0), [turned(wall(1.2, 1.13, to: 30))]) }
    private static var choroid: ModelPart { ModelPart("choroid", "choroid", .lilac, apart: Place(-0.45, 0, 0), [turned(wall(1.125, 1.065, to: 45)).finer(0.6)]) }
    private static var retina: ModelPart { ModelPart("retina", "retina", .apricot.calmer(0.45), apart: Place(-0.2, 0, 0), [
        turned(wall(1.06, 1.0, to: 62)).finer(0.6), .turned(Solid.arc(radius: 1, from: 75.5, to: 90).map { SIMD2($0.x * 0.55, $0.y - 0.02) }, from: .zero, along: Shape.disc).finer(0.4),
    ]) }

    private static var cornea: ModelPart {
        let line = Solid.arc(radius: 0.8, from: 41.5, to: 90, around: SIMD2(0, 0.5))
        return ModelPart("cornea", "cornea", .glass, apart: Place(1.1, 0, 0), [.turned(line, from: .zero, along: Place(1, 0, 0)).finer(0.55)])
    }

    // MARK: - What is whole

    private static var iris: ModelPart {
        ModelPart("iris", "iris", .sage.calmer(0.35), apart: Place(0.75, 0, 0), [
            .turned([SIMD2(0.2, 0.8), SIMD2(0.24, 0.78), SIMD2(0.58, 0.74), SIMD2(0.6, 0.77), SIMD2(0.56, 0.81), SIMD2(0.23, 0.87), SIMD2(0.2, 0.84)], isClosed: true, along: Place(1, 0, 0)),
        ] + (0 ..< 40).map { index in
            let angle = Float(index) / 40 * 2 * .pi, (near, far) = (0.27 + 0.03 * Float(index % 3), 0.5 - 0.05 * Float(index % 2))
            func on(_ radius: Float) -> Place { Place(0.878 - 0.06 * (radius - 0.23) / 0.33, cos(angle) * radius, sin(angle) * radius) }
            return .line([on(near), on((near + far) / 2), on(far)], weight: 0.5)
        })
    }

    private static var lens: ModelPart {
        let front = (0 ... 14).map { step -> SIMD2<Float> in
            let angle = Float(step) / 14 * .pi / 2
            return SIMD2(cos(angle) * 0.46, sin(angle) * 0.16)
        }, back = (0 ... 14).map { step -> SIMD2<Float> in
            let angle = Float(step) / 14 * .pi / 2
            return SIMD2(sin(angle) * 0.46, -cos(angle) * 0.25)
        }
        return ModelPart("lens", "lens", .lilac, apart: Place(0.4, 0, 0), [.turned(back.map(Self.onAxis) + front.dropFirst().map(Self.onAxis), from: Place(0.6, 0, 0), along: Place(1, 0, 0))])
    }

    private static func onAxis(_ point: SIMD2<Float>) -> SIMD2<Float> { SIMD2(abs(point.x) < 1e-5 ? 0 : point.x, point.y) }

    /// What holds the lens.
    private static var fibers: ModelPart {
        ModelPart("fibers", "", .paper, apart: Place(0.4, 0, 0), (0 ..< 40).map { index in
            let angle = (Shape.walls.lowerBound + (Shape.walls.upperBound - Shape.walls.lowerBound) * Float(index) / 39) * .pi / 180, way = Place(0, sin(angle), -cos(angle))
            return .line([Place(0.61, 0, 0) + way * 0.45, Place(0.62, 0, 0) + way * 0.75], weight: 0.45)
        })
    }

    private static var ciliary: ModelPart {
        let line = Solid.arc(radius: 0.075, from: 60, to: 240, around: SIMD2(0.76, 0.63)) + Solid.arc(radius: 1.055, from: 26, to: 41)
        return ModelPart("ciliary", "ciliary muscle", .coral, apart: Place(0.15, 0, 0), [turned(line).finer(0.7)])
    }

    // MARK: - Behind it

    private static var nerve: ModelPart {
        let line = Solid.curve([Shape.disc * 1.04, Shape.disc * 1.32, Place(-1.75, -0.12, -0.42), Place(-2.2, -0.24, -0.4)])
        return ModelPart("nerve", "optic nerve", .apricot, apart: Place(-1.2, 0, 0), [
            .tube(line, radii: line.indices.map { 0.19 + 0.09 * exp(-Float($0) / 4) }),
        ])
    }

    /// The branches run over the inside of the retina from where the nerve comes in.
    private static var vessels: ModelPart {
        let branches: [(places: [SIMD2<Float>], size: Float)] = [
            ([SIMD2(112, -5), SIMD2(104, 12), SIMD2(118, 32), SIMD2(108, 56), SIMD2(122, 82), SIMD2(116, 104)], 0.03), ([SIMD2(118, 32), SIMD2(138, 50), SIMD2(136, 74), SIMD2(150, 94)], 0.02),
            ([SIMD2(108, 56), SIMD2(98, 74), SIMD2(102, 96)], 0.016), ([SIMD2(-62, -5), SIMD2(-80, 14), SIMD2(-64, 36), SIMD2(-74, 60), SIMD2(-62, 84), SIMD2(-70, 104)], 0.03),
            ([SIMD2(-64, 36), SIMD2(-46, 52), SIMD2(-42, 74), SIMD2(-30, 92)], 0.02), ([SIMD2(-74, 60), SIMD2(-90, 72), SIMD2(-88, 94)], 0.016),
            ([SIMD2(-150, -5), SIMD2(-136, 20), SIMD2(-146, 44), SIMD2(-132, 66)], 0.02), ([SIMD2(172, -5), SIMD2(160, 18), SIMD2(172, 38), SIMD2(160, 58)], 0.017),
        ]
        return ModelPart("vessels", "blood vessels", .coral, apart: Place(-0.2, 0, 0), branches.map { branch in
            let whole = Solid.curve(branch.places.map { Shape.onRetina($0.x, $0.y) }, steps: 9), line = Array(whole.prefix(while: Shape.isOnWall))
            return .tube(line, radii: line.indices.map { branch.size * (1 - 0.65 * Float($0) / Float(whole.count)) * min(1, 0.15 + Float(line.count - 1 - $0) * 0.2) }).finer(0.3)
        })
    }

    private static var muscles: ModelPart {
        ModelPart("muscles", "eye muscles", .coral, apart: Place(-0.4, 0.5, 0), [Float(46), -28, -100].map(Shape.muscle))
    }
}

/// The measures of the eye. Its middle is at the origin, and its walls reach out to 1.2.
enum EyeShape {
    /// Around the x axis: a quarter is open, in front and above.
    static let walls: ClosedRange<Float> = -172 ... 78

    /// Where the nerve leaves the eye.
    static let disc = simd_normalize(Place(-1, 0.02, -0.28)) * 1.0

    /// Whether the wall is still there, and was not cut away.
    static func isOnWall(_ place: Place) -> Bool {
        let angle = atan2(place.y, -place.z) * 180 / .pi
        return walls.contains(angle + 3) && walls.contains(angle - 3)
    }

    /// A place on the inside of the retina, so many degrees from where the nerve comes in, and in which direction.
    static func onRetina(_ turn: Float, _ reach: Float) -> Place {
        let pole = simd_normalize(disc), up = simd_normalize(Place(0, 1, 0) - pole * pole.y), side = simd_cross(up, pole)
        let (angle, away) = (turn * .pi / 180, (reach + 6) * .pi / 180)
        return (pole * cos(away) + (up * sin(angle) + side * cos(angle)) * sin(away)) * 0.985
    }

    /// A flat band from the side of the eye to behind it.
    static func muscle(turned degrees: Float) -> Solid {
        let line = Solid.curve([Place(0.62, 1.05, 0), Place(0.3, 1.2, 0), Place(-0.2, 1.24, 0), Place(-0.8, 1.02, 0), Place(-1.5, 0.66, 0), Place(-2.1, 0.44, 0)])
        let widths = line.indices.map { at -> Float in 0.11 + 0.1 * sin(Float(at) / Float(line.count - 1) * .pi) }
        let solid = Solid.band(line, widths: widths, thickness: 0.07, wide: Place(0, 0, 1))
        return solid.placed(by: .turned(degrees - 90, around: Place(1, 0, 0))).finer(0.85)
    }
}
