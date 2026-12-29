import simd

public typealias Place = SIMD3<Float>

/// An edge that a hand would draw whatever the side it is seen from: the rim of a rod, the corner of a box.
struct Crease: Sendable {
    let points: [Place]
    /// The normals of the two faces that meet at each point. They say whether it is an outline from here, an inner line or on the far side.
    let left: [Place]
    let right: [Place]
    var isClosed = false
    /// Drawn thinner than usual below 1, and not at all at 0.
    var weight: Float = 1
}

/// The surface of a solid, with what the pen needs to know of it.
struct Mesh: Sendable {
    struct Corner: Sendable {
        var place: Place
        var normal: Place
        /// How far this is across the lines that shade it, in the units of the model.
        var hatch: Float
        /// 1 where something was cut open, and 0 for its skin.
        var cut: Float = 0
        /// How much the pen shades here. None where its lines would run around a point, as they do on a target.
        var pen: Float = 1
        /// How heavy an outline is that runs through here.
        var weight: Float = 1
    }

    var corners: [Corner] = []
    /// Counterclockwise as seen from outside.
    var faces: [SIMD3<UInt32>] = []
    var creases: [Crease] = []

    static func + (a: Mesh, b: Mesh) -> Mesh {
        let start = UInt32(a.corners.count)
        return Mesh(corners: a.corners + b.corners, faces: a.faces + b.faces.map { $0 &+ SIMD3(repeating: start) }, creases: a.creases + b.creases)
    }

    /// Moved and turned. A mirrored one would be inside out.
    func placed(by placement: Placement) -> Mesh {
        Mesh(
            corners: corners.map { Corner(place: placement.point($0.place), normal: placement.direction($0.normal), hatch: $0.hatch, cut: $0.cut, pen: $0.pen, weight: $0.weight) },
            faces: faces,
            creases: creases.map {
                Crease(points: $0.points.map(placement.point), left: $0.left.map(placement.direction), right: $0.right.map(placement.direction), isClosed: $0.isClosed, weight: $0.weight)
            }
        )
    }

    /// Everything drawn finer, for small things.
    func finer(_ weight: Float) -> Mesh {
        let corners = corners.map { Corner(place: $0.place, normal: $0.normal, hatch: $0.hatch, cut: $0.cut, pen: $0.pen, weight: $0.weight * weight) }
        return Mesh(corners: corners, faces: faces, creases: creases.map { Crease(points: $0.points, left: $0.left, right: $0.right, isClosed: $0.isClosed, weight: $0.weight * weight) })
    }
}

/// Where something is and how it is turned. Never stretched.
public struct Placement: Sendable, Equatable {
    public var turn: simd_quatf
    public var shift: Place

    public init(turn: simd_quatf = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1), shift: Place = .zero) { (self.turn, self.shift) = (turn, shift) }

    public static let none = Placement()
    public static func shifted(_ shift: Place) -> Placement { Placement(shift: shift) }

    /// Turned around a line through a point, in degrees.
    public static func turned(_ degrees: Float, around axis: Place, through point: Place = .zero) -> Placement {
        let turn = simd_quatf(angle: degrees * .pi / 180, axis: simd_normalize(axis))
        return Placement(turn: turn, shift: point - turn.act(point))
    }

    func point(_ place: Place) -> Place { turn.act(place) + shift }
    func direction(_ way: Place) -> Place { turn.act(way) }

    /// First this one, and then the other.
    public func then(_ next: Placement) -> Placement { Placement(turn: next.turn * turn, shift: next.point(shift)) }
    var inverse: Placement { Placement(turn: turn.inverse, shift: turn.inverse.act(-shift)) }

    /// Takes the z axis to another one, and the origin to a point.
    static func standing(on point: Place, along axis: Place) -> Placement {
        let way = simd_normalize(axis), up = Place(0, 0, 1)
        let turn = simd_dot(way, up) < -0.9999 ? simd_quatf(angle: .pi, axis: Place(1, 0, 0)) : simd_quatf(from: up, to: way)
        return Placement(turn: turn, shift: point)
    }
}
