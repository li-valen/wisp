import WispMath

/// A vector on the plane, drawn with its image.
public struct PlaneVector: Equatable, Sendable, Identifiable {
    public let x: PlaneNumber
    public let y: PlaneNumber
    /// Its name, or "".
    public let label: String

    public init(_ x: PlaneNumber, _ y: PlaneNumber, label: String = "") { (self.x, self.y, self.label) = (x, y, label) }

    /// What `@focus` calls it. Sending one again replaces it.
    public var id: String { label.isEmpty ? "\(x.text) \(y.text)" : label }

    /// 0 or 1 when it is one of the two basis vectors, which every plane has. Its name then goes to the arrow that is there.
    var basisIndex: Int? { (x.value, y.value) == (1, 0) ? 0 : (x.value, y.value) == (0, 1) ? 1 : nil }
}

/// What a board says about a plane: a matrix, and some vectors to follow. Immutable, like the board it is on.
public struct PlaneFigure: Equatable, Sendable {
    /// Nil until its line arrived. Without one there is nothing to show.
    public let matrix: Matrix2?
    public let vectors: [PlaneVector]

    public init(matrix: Matrix2? = nil, vectors: [PlaneVector] = []) { (self.matrix, self.vectors) = (matrix, vectors) }

    var isEmpty: Bool { matrix == nil && vectors.isEmpty }

    func with(_ matrix: Matrix2) -> PlaneFigure { PlaneFigure(matrix: matrix, vectors: vectors) }

    /// More vectors than `MathLimits` allows leave it as it is.
    func adding(_ vector: PlaneVector) -> PlaneFigure {
        guard vectors.contains(where: { $0.id == vector.id }) else {
            return vectors.count < MathLimits.vectors ? PlaneFigure(matrix: matrix, vectors: vectors + [vector]) : self
        }
        return PlaneFigure(matrix: matrix, vectors: vectors.map { $0.id == vector.id ? vector : $0 })
    }

    // MARK: As text

    /// The lines of the stream that make it. The vectors come first, so that they are there when the plane starts to move.
    var drawLines: [String] {
        vectors.map { "@vector \($0.x.text) \($0.y.text)" + ($0.label.isEmpty ? "" : " " + ReplySplitter.quoted($0.label)) }
            + (matrix.map { ["@matrix " + $0.entries.map(\.text).joined(separator: " ")] } ?? [])
    }

    /// What someone may ask about, as it is read aloud.
    var spokenNames: [String] { isEmpty ? [] : Self.names + vectors.map { MathText.spoken($0.label) } }

    private static let names = [
        "plane", "grid", "determinant", "area", "trace", "eigenvalue", "eigenvalues", "eigenvector", "eigenvectors", "basis", "kernel", "image",
        "rank", "rotation", "reflection", "shear", "projection",
    ]
}

public extension MathLimits {
    /// Vectors on a plane, next to the two of the basis.
    static let vectors = 4
}
