import Foundation
import simd

/// A reflecting telescope on a stand with one arm. Its tube is open on the side, so that one sees the way of the light: down to the large mirror, back up to
/// the small one, and out to the eye. The handle `tilt` lowers the tube.
extension ModelBook {
    public static let telescope = Model("Telescope", seenFrom: Viewpoint(yaw: 14, pitch: 15), ground: Shape.ground, zoom: 1.04, handles: ["tilt"], parts: [
        tube, mirror, smallMirror, holder, eyepiece, finder, light, arm, base,
    ])

    private typealias Shape = TelescopeShape

    /// Something on the tube, which lies along the x axis until it is raised.
    private static func onTube(_ id: String, _ name: String, _ paint: ModelPaint, apart: Place, _ solids: [Solid]) -> ModelPart {
        let raise = Placement.turned(Shape.raised, around: Place(0, 0, 1))
        return ModelPart(id, name, paint, apart: raise.turn.act(apart), moves: { raise.then(.turned(-28 * $0["tilt"], around: Place(0, 0, 1))) }, solids)
    }

    private static func along(_ line: [SIMD2<Float>], isClosed: Bool = true, arc: ClosedRange<Float> = 0 ... 360) -> Solid {
        .turned(line, isClosed: isClosed, arc: arc, from: .zero, along: Place(1, 0, 0))
    }

    /// A pipe between two places along the tube.
    private static func pipe(_ from: Float, _ to: Float, _ outer: Float, _ inner: Float, arc: ClosedRange<Float> = 0 ... 360) -> Solid {
        along([SIMD2(inner, from), SIMD2(outer, from), SIMD2(outer, to), SIMD2(inner, to)], arc: arc)
    }

    // MARK: - The tube

    private static var tube: ModelPart {
        onTube("tube", "tube", .paper, apart: Place(0, 0, -1.1), [
            // Its walls are one sheet. The edges of a thinner pipe that end in a ring are drawn by the ring.
            along([SIMD2(0.62, -1.2), SIMD2(0.62, 1.4)], isClosed: false, arc: Shape.walls),
            along([SIMD2(0.62, 1.4), SIMD2(0.62, 1.94)], isClosed: false).finer(0.8), along([SIMD2(0.62, -1.5), SIMD2(0.62, -1.2)], isClosed: false).finer(0.8),
            pipe(1.32, 1.46, 0.66, 0.6).finer(0.8), pipe(-1.28, -1.14, 0.66, 0.6).finer(0.8), pipe(1.88, 1.98, 0.655, 0.58).finer(0.75), pipe(-1.58, -1.47, 0.655, 0).finer(0.8),
        ])
    }

    private static var mirror: ModelPart {
        let hollow = (0 ... 12).map { step -> SIMD2<Float> in
            let radius = 0.54 * (1 - Float(step) / 12)
            return SIMD2(radius, -1.14 + radius * radius * 0.2)
        }
        return onTube("mirror", "main mirror", .lilac.calmer(0.02), apart: Place(-1.3, 0, 0), [along([SIMD2(0, -1.3), SIMD2(0.54, -1.3)] + hollow, isClosed: false)] + glint)
    }

    /// Two short strokes across the mirror, as one draws whatever reflects.
    private static var glint: [Solid] {
        [(Float(-0.06), Float(0.2)), (0.07, 0.12)].map { middle, half in
            .line([Float(-1), 0, 1].map { step in
                let (up, side) = (middle + 0.1 + step * half, -middle + step * half)
                return Place(-1.13 + (up * up + side * side) * 0.2, up, side)
            }, weight: 0.6)
        }
    }

    private static var smallMirror: ModelPart {
        let disk = Solid.turned([SIMD2(0, -0.035), SIMD2(0.17, -0.035), SIMD2(0.17, 0.02), SIMD2(0, 0.02)], along: Place(-1, 1, 0))
        return onTube("small", "small mirror", .lilac, apart: Place(0.5, 0, 0.9), [disk.shifted(Place(Shape.fold, 0, 0)).finer(0.75)])
    }

    /// Four thin vanes that hold the small mirror.
    private static var holder: ModelPart {
        let vanes = (0 ..< 4).map { Solid.box(Place(1.17, 0.3425, 0), Place(0.07, 0.495, 0.014)).placed(by: .turned(Float($0) * 90 + 45, around: Place(1, 0, 0))) }
        return onTube("holder", "", .paper, apart: Place(0.5, 0, 0.9), vanes.map { $0.finer(0.6) } + [
            Solid.rod(Place(1.06, 0, 0), Place(1.26, 0, 0), radius: 0.09).finer(0.7), Solid.rod(Place(0.96, 0, 0), Place(1.07, 0, 0), radius: 0.03).finer(0.6),
        ])
    }

    private static var eyepiece: ModelPart {
        let line: [SIMD2<Float>] = [
            SIMD2(0, 0.58), SIMD2(0.2, 0.58), SIMD2(0.2, 0.67), SIMD2(0.14, 0.7), SIMD2(0.14, 0.86), SIMD2(0.11, 0.86), SIMD2(0.11, 0.98), SIMD2(0.125, 1), SIMD2(0.125, 1.12),
            SIMD2(0.09, 1.16), SIMD2(0, 1.16),
        ]
        return onTube("eyepiece", "eyepiece", .apricot, apart: Place(0, 0.8, 0), [
            Solid.turned(line, from: Place(Shape.fold, 0, 0), along: Place(0, 1, 0)).finer(0.85),
            Solid.rod(Place(Shape.fold - 0.24, 0.77, 0), Place(Shape.fold - 0.14, 0.77, 0), radius: 0.055).finer(0.6),
            Solid.rod(Place(Shape.fold + 0.14, 0.77, 0), Place(Shape.fold + 0.24, 0.77, 0), radius: 0.055).finer(0.6),
        ])
    }

    private static var finder: ModelPart {
        let (height, depth) = (Float(0.78), Float(-0.26))
        let line: [SIMD2<Float>] = [SIMD2(0, 0), SIMD2(0.055, 0), SIMD2(0.055, 0.14), SIMD2(0.045, 0.16), SIMD2(0.045, 0.5), SIMD2(0.08, 0.6), SIMD2(0.08, 0.78), SIMD2(0, 0.78)]
        return onTube("finder", "finder", .sage, apart: Place(-0.3, 0.7, -0.3), [
            Solid.turned(line, from: Place(-0.35, height, depth), along: Place(1, 0, 0)).finer(0.75),
            Solid.box(Place(-0.1, 0.66, depth + 0.02), Place(0.05, 0.2, 0.05)).finer(0.6), Solid.box(Place(0.14, 0.66, depth + 0.02), Place(0.05, 0.2, 0.05)).finer(0.6),
        ])
    }

    // MARK: - The light

    private static var light: ModelPart {
        let rays = [Float(0.4), -0.4].flatMap { height -> [Solid] in
            let (far, low, turn, eye) = (
                Place(2.75, height, 0.02), Place(-1.14 + height * height * 0.2, height, 0.02), Place(Shape.fold + height * 0.16, height * 0.16, 0.02), Place(Shape.fold + height * 0.07, 1.5, 0.02)
            )
            let halfway = (far + low) / 2 + Place(0.95, 0, 0)
            return [.line([far, low], weight: 0.95), .line([low, turn], weight: 0.95), .line([turn, eye], weight: 0.95), .cone(halfway + Place(0.09, 0, 0), halfway - Place(0.09, 0, 0), radius: 0.04).finer(0)]
        }
        return onTube("light", "light", .ray, apart: .zero, rays)
    }

    // MARK: - The stand

    private static var arm: ModelPart {
        let top = Solid.arc(radius: 0.36, from: -12, to: 192), foot: [SIMD2<Float>] = [SIMD2(-0.62, Shape.floor), SIMD2(0.62, Shape.floor)]
        return ModelPart("arm", "arm", .apricot, apart: Place(0, -0.2, -1.5), [
            .plate(foot + top, holes: [Solid.circle(0.13, around: SIMD2(0, -0.95)).reversed()], thickness: 0.15).shifted(Place(0, 0, -0.74)),
            .rod(Place(0, 0, -0.76), Place(0, 0, -0.66), radius: 0.2), Solid.rod(Place(0, 0, -1.02), Place(0, 0, -0.88), radius: 0.17),
        ])
    }

    private static var base: ModelPart {
        let feet = [Float(30), 150, 270].map { degrees -> Solid in
            let angle = degrees * .pi / 180, place = Place(cos(angle) * 0.82, 0, sin(angle) * 0.82)
            return Solid.rod(place + Place(0, Shape.ground, 0), place + Place(0, Shape.floor - 0.2, 0), radius: 0.11).finer(0.8)
        }
        let line = [SIMD2<Float>(0, Shape.floor - 0.22), SIMD2(0.98, Shape.floor - 0.22), SIMD2(0.98, Shape.floor - 0.12), SIMD2(0.9, Shape.floor - 0.12), SIMD2(0.9, Shape.floor), SIMD2(0, Shape.floor)]
        return ModelPart("base", "base", .sage, apart: Place(0, -0.8, 0), [.turned(line, along: Place(0, 1, 0))] + feet)
    }
}

/// The measures of the telescope. The tube turns around the origin.
enum TelescopeShape {
    static let raised: Float = 38
    static let floor: Float = -1.72, ground: Float = -2.06
    /// Where the light turns off toward the eye.
    static let fold: Float = 0.95
    /// Around the tube: it is open toward whoever looks at it.
    static let walls: ClosedRange<Float> = -130 ... 126
}
