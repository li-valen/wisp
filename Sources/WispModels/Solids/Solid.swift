import Foundation
import simd

/// What a model is built of. Lengths are in units of the model, whatever they are: a picture is always as large as its paper.
public struct Solid: Sendable {
    let mesh: Mesh

    private init(_ mesh: Mesh) { self.mesh = mesh }

    // MARK: - Solids

    public static func box(_ center: Place, _ size: Place) -> Solid {
        let (x, y) = (size.x / 2, size.y / 2)
        let plate = Plate(outline: [SIMD2(-x, -y), SIMD2(x, -y), SIMD2(x, y), SIMD2(-x, y)], thickness: size.z)
        return Solid(plate.mesh.placed(by: .shifted(center + Place(0, 0, size.z / 2))))
    }

    public static func rod(_ from: Place, _ to: Place, radius: Float) -> Solid { cone(from, to, radius: radius, tip: radius) }

    /// A cone, or a piece of one if its tip has a size.
    public static func cone(_ from: Place, _ to: Place, radius: Float, tip: Float = 0) -> Solid {
        turned([SIMD2(0, 0), SIMD2(radius, 0)] + (tip > 0 ? [SIMD2(tip, simd_distance(from, to))] : []) + [SIMD2(0, simd_distance(from, to))], from: from, along: to - from)
    }

    public static func ball(_ center: Place, radius: Float) -> Solid {
        turned(arc(radius: radius, from: -90, to: 90), from: center, along: Place(0, 1, 0))
    }

    public static func ring(_ center: Place, along axis: Place, radius: Float, thickness: Float) -> Solid {
        turned(arc(radius: thickness, from: -180, to: 180, around: SIMD2(radius, 0)).dropLast(), isClosed: true, from: center, along: axis)
    }

    /// A line turned around an axis. It goes up along the outside: distance from the axis, and height.
    /// - Parameter arc: In degrees. Less than all around cuts it open. `Solid.angle` says where a place is.
    public static func turned(_ line: some Sequence<SIMD2<Float>>, isClosed: Bool = false, arc: ClosedRange<Float> = 0 ... 360, from foot: Place = .zero, along axis: Place = Place(0, 0, 1)) -> Solid {
        Solid(Turned(line: Array(line), isClosed: isClosed, arc: arc).mesh.placed(by: .standing(on: foot, along: axis)))
    }

    /// A flat shape in the xy plane that goes back from z = 0.
    public static func plate(_ outline: [SIMD2<Float>], holes: [[SIMD2<Float>]] = [], thickness: Float, isCut: Bool = false) -> Solid {
        Solid(Plate(outline: outline, holes: holes, thickness: thickness, isCut: isCut).mesh)
    }

    /// The same with another shape right behind it, so that both are one thing: a block with holes that do not go through.
    /// - Parameter depth: How deep the holes are.
    public static func block(_ outline: [SIMD2<Float>], backed back: [SIMD2<Float>], depth: Float, thickness: Float, isCut: Bool = false) -> Solid {
        let front = Plate(outline: outline, thickness: depth, isCut: isCut, sides: .front).mesh
        return Solid(front + Plate(outline: back, thickness: thickness - depth, sides: .back).mesh.placed(by: .shifted(Place(0, 0, -depth))))
    }

    /// A round thing along a line, as thick at each point as it says.
    public static func tube(_ line: [Place], radii: [Float]) -> Solid { Solid(Tube(line: line, radii: radii).mesh) }
    public static func tube(_ line: [Place], radius: Float) -> Solid { tube(line, radii: line.map { _ in radius }) }

    /// A flat one, so wide to each side at each point, such as a muscle or a strap.
    public static func band(_ line: [Place], widths: [Float], thickness: Float, wide: Place) -> Solid {
        Solid(Tube(line: line, radii: widths, steps: 20, flatness: thickness / (widths.max() ?? 1), wide: wide).mesh)
    }

    /// A wire around an axis.
    public static func spring(_ from: Place, _ to: Place, radius: Float, wire: Float, turns: Float) -> Solid {
        let steps = Int(turns * 26), length = simd_distance(from, to)
        let line = (0 ... steps).map { step -> Place in
            let part = Float(step) / Float(steps), angle = part * turns * 2 * .pi
            // Its ends lie flat, as those of a real one do.
            let height = min(1, max(0, (part - 0.5) * 1.14 + 0.5))
            return Place(cos(angle) * radius, sin(angle) * radius, wire + height * (length - wire * 2))
        }
        return Solid(Tube(line: line, radii: line.map { _ in wire }, steps: 10).mesh.placed(by: .standing(on: from, along: to - from)))
    }

    /// Only a line of the pen, without a body.
    public static func line(_ points: [Place], weight: Float = 1) -> Solid {
        Solid(Mesh(creases: [Crease(points: points, left: points.map { _ in .zero }, right: points.map { _ in .zero }, weight: weight)]))
    }

    // MARK: - Together

    public static func + (a: Solid, b: Solid) -> Solid { Solid(a.mesh + b.mesh) }
    public static func all(_ solids: [Solid]) -> Solid { Solid(solids.reduce(Mesh()) { $0 + $1.mesh }) }

    public func placed(by placement: Placement) -> Solid { Solid(mesh.placed(by: placement)) }
    public func shifted(_ shift: Place) -> Solid { placed(by: .shifted(shift)) }
    /// With thinner lines, for something small.
    public func finer(_ weight: Float) -> Solid { Solid(mesh.finer(weight)) }

    // MARK: - Lines to turn and to cut out

    /// A piece of a circle, in degrees: 0 is to the right, and 90 is up.
    public static func arc(radius: Float, from: Float, to: Float, around center: SIMD2<Float> = .zero, steps: Int? = nil) -> [SIMD2<Float>] {
        let count = steps ?? max(4, Int((abs(to - from) / 6).rounded()))
        return (0 ... count).map { step in
            let angle = (from + (to - from) * Float(step) / Float(count)) * .pi / 180
            // A ball has to end on its axis, or it has a hole that nobody sees.
            let point = SIMD2(cos(angle), sin(angle)) * radius
            return center + SIMD2(abs(point.x) < 1e-5 * radius ? 0 : point.x, abs(point.y) < 1e-5 * radius ? 0 : point.y)
        }
    }

    public static func circle(_ radius: Float, around center: SIMD2<Float> = .zero) -> [SIMD2<Float>] { Array(arc(radius: radius, from: 0, to: 360, around: center).dropLast()) }

    /// A smooth line through these places.
    public static func curve(_ places: [Place], steps: Int = 10) -> [Place] {
        guard places.count > 2 else { return places }
        return (0 ..< places.count - 1).flatMap { at -> [Place] in
            let (a, b, c, d) = (places[max(at - 1, 0)], places[at], places[at + 1], places[min(at + 2, places.count - 1)])
            return (0 ..< steps).map { step in
                let t = Float(step) / Float(steps), (t2, t3) = (t * t, t * t * t)
                let first = b * 2 + (c - a) * t, second = a * 2 - b * 5 + c * 4 - d, third = b * 3 - a - c * 3 + d
                return (first + second * t2 + third * t3) / 2
            }
        } + [places[places.count - 1]]
    }
}
