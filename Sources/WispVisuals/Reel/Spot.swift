import CoreGraphics

/// A place or a vector in the numbers of a stage, with y pointing up.
public typealias Spot = SIMD2<Double>

public extension Spot {
    static let origin = Spot(0, 0)

    var length: Double { hypot(x, y) }
    var isFinite: Bool { x.isFinite && y.isFinite }

    func distance(to other: Spot) -> Double { (self - other).length }
    func mixed(with other: Spot, by part: Double) -> Spot { self + (other - self) * part }
    func turned(by angle: Double) -> Spot { Spot(x * cos(angle) - y * sin(angle), x * sin(angle) + y * cos(angle)) }
}

/// A linear map of the plane, by its rows: (a b / c d).
public struct LinearMap: Equatable, Sendable {
    public let a: Double, b: Double, c: Double, d: Double

    public init(_ a: Double, _ b: Double, _ c: Double, _ d: Double) { (self.a, self.b, self.c, self.d) = (a, b, c, d) }

    public static let identity = LinearMap(1, 0, 0, 1)

    public static func turn(_ angle: Double) -> LinearMap { LinearMap(cos(angle), -sin(angle), sin(angle), cos(angle)) }

    public var determinant: Double { a * d - b * c }
    public var trace: Double { a + d }

    public func callAsFunction(_ spot: Spot) -> Spot { Spot(a * spot.x + b * spot.y, c * spot.x + d * spot.y) }

    /// Whether it only turns, mirrors and scales.
    var keepsShape: Bool {
        let (first, second) = (Spot(a, c), Spot(b, d))
        let size = max(first.length, second.length)
        return size == 0 || abs(first.length - second.length) < 1e-9 * size && abs((first * second).sum()) < 1e-9 * size * size
    }

    /// This map after another one.
    public func after(_ first: LinearMap) -> LinearMap {
        let (left, right) = (self(Spot(first.a, first.c)), self(Spot(first.b, first.d)))
        return LinearMap(left.x, right.x, left.y, right.y)
    }

    func mixed(with other: LinearMap, by part: Double) -> LinearMap {
        func mix(_ from: Double, _ to: Double) -> Double { from + (to - from) * part }
        return LinearMap(mix(a, other.a), mix(b, other.b), mix(c, other.c), mix(d, other.d))
    }

    // MARK: - The way there

    /// The map partway from doing nothing to all of it: the movement that "apply" shows.
    ///
    /// Points run along straight lines whenever that never folds the plane on the way. A map that turns has no such lines, so
    /// the plane turns with it, at an even rate. Only a map that folds the plane over, or flattens it, passes through a flat plane,
    /// because then there is no other way.
    public func part(_ part: Double) -> LinearMap {
        if part <= 0 { return .identity }
        if part >= 1 { return self }
        if trace * trace < 4 * determinant { return spiral(part) }
        if determinant > 0, trace < 0 { return halfTurn(part) }
        return LinearMap.identity.mixed(with: self, by: part)
    }

    /// The real power of a map with complex eigenvalues r e^(±iθ): M^s = r^s (cos sθ I + sin sθ J), where J = (M/r - cos θ I) / sin θ.
    private func spiral(_ part: Double) -> LinearMap {
        let size = determinant.squareRoot()
        let turn = acos(max(-1, min(1, trace / 2 / size)))
        let (scale, along, across) = (pow(size, part), cos(part * turn), sin(part * turn) / sin(turn))
        let still = cos(turn)
        return LinearMap(
            scale * (along + across * (a / size - still)), scale * across * b / size,
            scale * across * c / size, scale * (along + across * (d / size - still))
        )
    }

    /// Two negative eigenvalues: half a turn, while the rest of the map stretches. Minus this map has positive ones, so its straight
    /// way never folds.
    private func halfTurn(_ part: Double) -> LinearMap {
        LinearMap.turn(.pi * part).after(LinearMap.identity.mixed(with: LinearMap(-a, -b, -c, -d), by: part))
    }
}

/// A linear map and then a shift. Everything that moves as a whole on a stage moves by one of these.
public struct Placement: Equatable, Sendable {
    public let map: LinearMap
    public let shift: Spot

    public init(map: LinearMap = .identity, shift: Spot = .origin) { (self.map, self.shift) = (map, shift) }

    public static let still = Placement()

    /// A map that leaves this spot where it is.
    public init(_ map: LinearMap, around center: Spot) { self.init(map: map, shift: center - map(center)) }

    public func callAsFunction(_ spot: Spot) -> Spot { map(spot) + shift }
    public func after(_ first: Placement) -> Placement { Placement(map: map.after(first.map), shift: self(first.shift)) }
}
