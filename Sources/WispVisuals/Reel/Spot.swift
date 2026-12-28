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

/// A linear map by its rows: (a b / c d).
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

    /// Relative to the size of the map. Entries such as `cos(pi)` are never exact.
    private static let nothing = 1e-9

    /// The map partway from doing nothing to all of it: the movement that "apply" shows.
    ///
    /// This is the law of Wisp's own plane (`PlaneMotion`), so that one matrix moves in one way wherever it is shown, and a test holds
    /// the two together. With an eigenline every point goes straight to its image, and the line stays all the way. Without one, the plane
    /// turns and stretches at once. When all lines that stay point back, that is half a turn: going straight would press the plane flat, which is
    /// for maps that turn it over.
    public func part(_ part: Double) -> LinearMap {
        if part <= 0 { return .identity }
        if part >= 1 { return self }
        guard isTurn else { return LinearMap.identity.mixed(with: self, by: part) }
        // The turn that is closest to the map. What it leaves over only stretches, along two directions at a right angle.
        let angle = atan2(c - b, a + d)
        return .turn(angle * part).after(LinearMap.identity.mixed(with: LinearMap.turn(-angle).after(self), by: part))
    }

    /// Whether no direction stays on its line, or whatever does points back.
    private var isTurn: Bool {
        let gap = a - d, size = max(abs(a), abs(b), abs(c), abs(d))
        if determinant > Self.nothing * size * size, trace < 0 { return true }
        return gap * gap + 4 * b * c < -Self.nothing * size * size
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
