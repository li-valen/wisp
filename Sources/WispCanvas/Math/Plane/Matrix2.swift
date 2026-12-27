import simd

/// Two rows of two entries, and everything that follows from them. A pure value: the same entries always give the same facts.
public struct Matrix2: Hashable, Sendable {
    public let a, b, c, d: PlaneNumber

    /// Row by row.
    public init(_ a: PlaneNumber, _ b: PlaneNumber, _ c: PlaneNumber, _ d: PlaneNumber) { (self.a, self.b, self.c, self.d) = (a, b, c, d) }

    var entries: [PlaneNumber] { [a, b, c, d] }

    /// Its columns are where the two basis vectors go.
    var map: simd_double2x2 { simd_double2x2(columns: ([a.value, c.value], [b.value, d.value])) }

    var facts: MatrixFacts { MatrixFacts(self) }

    /// Where a vector goes, both coordinates as exact as the facts.
    func image(of vector: PlaneVector) -> [PlaneValue] {
        [(a, b), (c, d)].map { Self.sum($0.0, vector.x, $0.1, vector.y) }
    }

    /// `a * x + b * y`.
    private static func sum(_ a: PlaneNumber, _ x: PlaneNumber, _ b: PlaneNumber, _ y: PlaneNumber) -> PlaneValue {
        let isDecimal = [a, x, b, y].contains(where: \.isDecimal)
        let (first, second) = (PlaneNumber(a.top * x.top, a.bottom * x.bottom), PlaneNumber(b.top * y.top, b.bottom * y.bottom))
        let under = first.bottom / commonDivisor(first.bottom, second.bottom)
        guard !under.multipliedReportingOverflow(by: second.bottom).overflow else { return PlaneValue(rounding: first.value + second.value) }
        let bottom = under * second.bottom
        let tops = [first, second].map { $0.top.multipliedReportingOverflow(by: bottom / $0.bottom) }
        let (top, isTooLarge) = tops[0].partialValue.addingReportingOverflow(tops[1].partialValue)
        guard !isTooLarge, !tops.contains(where: \.overflow) else { return PlaneValue(rounding: first.value + second.value) }
        return PlaneValue(top, over: bottom, isDecimal: isDecimal)
    }
}

/// What there is to say about a matrix. Exact, unless an entry is a decimal or its fractions are too fine for whole numbers.
struct MatrixFacts: Hashable, Sendable {
    /// A direction that stays on its line, and what its vectors are multiplied by.
    struct Eigenline: Hashable, Sendable {
        /// One unit long. Points to the right, or straight up.
        let direction: SIMD2<Double>
        let factor: PlaneValue
    }

    enum Eigen: Hashable, Sendable {
        /// No direction stays, because the plane turns.
        case none
        /// One or two do, the smaller factor first.
        case lines([Eigenline])
        /// All do, with the same factor.
        case every(PlaneValue)
    }

    let determinant: PlaneValue
    let trace: PlaneValue
    /// All of them in one line, also when they are not real.
    let eigenvalues: PlaneValue
    let eigen: Eigen
    let rank: Int
    /// The line that everything lands on, and the one that goes to zero. Only for rank 1.
    let image: SIMD2<Double>?
    let kernel: SIMD2<Double>?

    var eigenlines: [Eigenline] { if case let .lines(lines) = eigen { lines } else { [] } }

    init(_ matrix: Matrix2) {
        let map = matrix.map
        let isDecimal = matrix.entries.contains(where: \.isDecimal)
        // Whole numbers can run out for fractions with four digits below the line. Rounded numbers then take over, and the
        // paper says that they are.
        let whole = try? WholeMatrix(matrix)
        determinant = whole.map { PlaneValue($0.determinant, over: $0.under * $0.under, isDecimal: isDecimal) } ?? PlaneValue(rounding: map.determinant)
        trace = whole.map { PlaneValue($0.trace, over: $0.under, isDecimal: isDecimal) } ?? PlaneValue(rounding: map[0, 0] + map[1, 1])
        let isFlat = whole.map { $0.determinant == 0 } ?? (abs(map.determinant) < Self.nothing)
        rank = matrix.entries.allSatisfy { $0.top == 0 } ? 0 : isFlat ? 1 : 2
        image = rank == 1 ? Self.longer(map.columns.0, map.columns.1) : nil
        kernel = rank == 1 ? Self.longer([-map[1, 0], map[0, 0]], [-map[1, 1], map[0, 1]]) : nil
        let roots = whole.map { EigenRoots($0, isDecimal: isDecimal) } ?? EigenRoots(rounding: map)
        eigenvalues = roots.line
        eigen = Self.eigen(of: map, roots, isScalar: matrix.b.top == 0 && matrix.c.top == 0 && matrix.a.value == matrix.d.value)
    }

    /// Smaller determinants of rounded numbers count as zero.
    static let nothing = 1e-10

    private static func eigen(of map: simd_double2x2, _ roots: EigenRoots, isScalar: Bool) -> Eigen {
        guard let first = roots.real.first else { return .none }
        if isScalar { return .every(first) }
        return .lines(roots.real.map { factor in
            Eigenline(direction: longer([map[1, 0], factor.value - map[0, 0]], [factor.value - map[1, 1], map[0, 1]]), factor: factor)
        })
    }

    /// Two vectors on the same line, of which one may be zero. The longer one gives the direction more exactly.
    private static func longer(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> SIMD2<Double> {
        let direction = simd_normalize(simd_length_squared(a) >= simd_length_squared(b) ? a : b)
        let isBackward = direction.x < -1e-12 || (abs(direction.x) <= 1e-12 && direction.y < 0)
        return isBackward ? -direction : direction
    }
}

/// The matrix as whole numbers over one that they share, which is what keeps the facts exact.
private struct WholeMatrix {
    struct TooLarge: Error {}

    let under: Int
    let trace: Int
    let determinant: Int
    /// Four times what is under the root in the formula for the eigenvalues.
    let discriminant: Int

    init(_ matrix: Matrix2) throws {
        let under = try matrix.entries.reduce(1) { try Self.product($0 / commonDivisor($0, $1.bottom), $1.bottom) }
        let whole = try matrix.entries.map { try Self.product($0.top, under / $0.bottom) }
        let (a, b, c, d) = (whole[0], whole[1], whole[2], whole[3])
        self.under = under
        _ = try Self.product(under, under)
        trace = try Self.sum(a, d)
        determinant = try Self.sum(Self.product(a, d), -Self.product(b, c))
        let gap = try Self.sum(a, -d)
        discriminant = try Self.sum(Self.product(gap, gap), Self.product(4, Self.product(b, c)))
    }

    private static func product(_ a: Int, _ b: Int) throws -> Int {
        let (product, isTooLarge) = a.multipliedReportingOverflow(by: b)
        guard !isTooLarge else { throw TooLarge() }
        return product
    }

    private static func sum(_ a: Int, _ b: Int) throws -> Int {
        let (sum, isTooLarge) = a.addingReportingOverflow(b)
        guard !isTooLarge else { throw TooLarge() }
        return sum
    }
}

/// The eigenvalues, one by one and as a line on the paper.
private struct EigenRoots {
    /// The real ones, the smallest first. One that counts twice is here once.
    let real: [PlaneValue]
    let line: PlaneValue

    private init(real: [PlaneValue], line: PlaneValue) { (self.real, self.line) = (real, line) }

    init(_ matrix: WholeMatrix, isDecimal: Bool) {
        let (trace, discriminant) = (matrix.trace, matrix.discriminant)
        let under = matrix.under * 2
        let (part, root) = Self.simplified(discriminant.magnitude)
        func number(_ top: Int) -> PlaneValue { PlaneValue(top, over: under, isDecimal: isDecimal) }
        if discriminant == 0 {
            self.init(real: [number(trace)], line: number(trace).twice())
        } else if root == 1, discriminant > 0 {
            let both = [number(trace - part), number(trace + part)]
            self.init(real: both, line: PlaneValue(listing: both))
        } else if isDecimal {
            self.init(center: number(trace), square: Double(discriminant) / Double(under) / Double(under), exactSwing: root == 1 ? number(part) : nil)
        } else {
            let value = PlaneValue.Root(whole: trace, part: part, root: root, under: under, isImaginary: discriminant < 0)
            self.init(real: discriminant < 0 ? [] : [PlaneValue(value, .minus), PlaneValue(value, .plus)], line: PlaneValue(value, .both))
        }
    }

    init(rounding map: simd_double2x2) {
        let gap = map[0, 0] - map[1, 1]
        self.init(center: PlaneValue(rounding: (map[0, 0] + map[1, 1]) / 2), square: gap * gap / 4 + map[1, 0] * map[0, 1], exactSwing: nil)
    }

    /// `center` plus and minus the root of `square`, as decimals.
    private init(center: PlaneValue, square: Double, exactSwing: PlaneValue?) {
        let swing = exactSwing ?? PlaneValue(rounding: abs(square).squareRoot())
        if square < -MatrixFacts.nothing {
            self.init(real: [], line: PlaneValue(real: center, imaginary: swing))
        } else if square < MatrixFacts.nothing {
            self.init(real: [center], line: center.twice())
        } else {
            let both = [-1, 1].map { PlaneValue(rounding: center.value + $0 * swing.value) }
            self.init(real: both, line: PlaneValue(listing: both))
        }
    }

    /// `part` and `root` with `part * part * root == number`, where no square is left in `root`.
    private static func simplified(_ number: UInt) -> (part: Int, root: Int) {
        guard number > 0 else { return (0, 1) }
        var (part, root, rest, divisor) = (UInt(1), UInt(1), number, UInt(2))
        while divisor * divisor * divisor <= rest {
            while rest.isMultiple(of: divisor * divisor) { (part, rest) = (part * divisor, rest / (divisor * divisor)) }
            if rest.isMultiple(of: divisor) { (root, rest) = (root * divisor, rest / divisor) }
            divisor += divisor == 2 ? 1 : 2
        }
        // What is left has at most two prime factors, so it is a square or has none in it.
        let side = UInt(Double(rest).squareRoot().rounded())
        let isSquare = side * side == rest
        return (Int(clamping: isSquare ? part * side : part), Int(clamping: isSquare ? root : root * rest))
    }
}
