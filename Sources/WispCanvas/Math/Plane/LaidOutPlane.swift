import CoreGraphics
import simd
import WispMath

/// The square of paper that shows the plane, with the origin in its middle and y pointing up.
struct PlaneFrame: Equatable, Sendable {
    let frame: CGRect
    /// How many units there are from the middle to an edge.
    let reach: Double
    /// How many units there are from one line of the grid to the next.
    let step: Double

    /// One unit in points.
    var unit: Double { Double(frame.width) / 2 / reach }

    func place(_ point: SIMD2<Double>) -> CGPoint {
        CGPoint(x: Double(frame.midX) + point.x * unit, y: Double(frame.midY) - point.y * unit)
    }

    /// The ends of a line through the origin, where it leaves the square.
    func ends(of direction: SIMD2<Double>) -> (CGPoint, CGPoint) {
        let far = direction * (reach / max(abs(direction.x), abs(direction.y), 1e-9))
        return (place(far), place(-far))
    }
}

/// A plane with everything in its place, in points with the origin at the top left. Safe to make on any thread.
public struct LaidOutPlane: Equatable, Sendable {
    /// Which ink something is in. Things that belong together share one, wherever they are on the sheet.
    enum Tint: Sendable { case ink, soft, note, first, second, line }

    /// When a label is there. What it says about the start is wrong at the end, and the other way around.
    enum Shown: Sendable { case always, before, after }

    struct Label: Sendable, Identifiable {
        let id: String
        let text: LabelText
        /// What the text says, as it was written.
        let source: String
        let frame: CGRect
        let tint: Tint
        let shown: Shown
    }

    /// One line of what Wisp worked out.
    struct Fact: Sendable, Identifiable {
        struct Layer: Sendable {
            let text: LabelText
            let corner: CGPoint
            let tint: Tint
        }

        let id: String
        let layers: [Layer]
        let frame: CGRect

        func moved(by offset: CGPoint) -> Fact {
            Fact(
                id: id, layers: layers.map { Layer(text: $0.text, corner: $0.corner + offset, tint: $0.tint) },
                frame: frame.offsetBy(dx: offset.x, dy: offset.y)
            )
        }
    }

    public let board: MathBoard
    /// The sheet of paper. It never changes, whatever the matrix is.
    public let size: CGSize
    /// The room that the layout was given.
    let room: CGSize
    let plane: PlaneFrame
    let matrix: Matrix2
    let facts: MatrixFacts
    let labels: [Label]
    let lines: [Fact]
    /// How often the user asked to see the motion again.
    let plays: Int

    public var title: String { board.title }
    var focus: PlaneFocus? { PlaneFocus(board) }
    var isReadable: Bool { plane.frame.width >= Self.smallestSide }
    private static let smallestSide: CGFloat = 220

    /// Everything here follows from these.
    public static func == (a: LaidOutPlane, b: LaidOutPlane) -> Bool {
        a.board == b.board && a.room == b.room && a.size == b.size && a.plays == b.plays
    }

    /// The same plane, to be moved once more.
    func replayed() -> LaidOutPlane { played(plays + 1) }

    func played(_ plays: Int) -> LaidOutPlane {
        LaidOutPlane(board: board, size: size, room: room, plane: plane, matrix: matrix, facts: facts, labels: labels, lines: lines, plays: plays)
    }

    /// What VoiceOver says for the whole plane.
    var spokenSummary: String {
        let name = MathRenderer.readable
        func about(_ values: PlaneValue...) -> String { values.contains(where: \.isRounded) ? "about " : "" }
        let columns = [("One across", matrix.a, matrix.c), ("One up", matrix.b, matrix.d)].map { "\($0) goes to \($1.text), \($2.text)" }
        let values = [("Determinant", facts.determinant), ("trace", facts.trace), ("eigenvalues", facts.eigenvalues)]
        let vectors = board.plane.vectors.map { vector in
            let image = matrix.image(of: vector)
            return "\(MathText.spoken(vector.label.isEmpty ? "The vector \(vector.id)" : vector.label)) goes to \(about(image[0], image[1]))\(name(image.map(\.latex).joined(separator: ", ")))"
        }
        let said = [MathText.spoken(title)] + columns + [values.map { "\($0) \(about($1))\(name($1.latex))" }.joined(separator: ", ")] + vectors + [facts.note]
        return said.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ". ")
    }
}

public extension LaidOutSheet {
    /// A plane to be moved once more, or nil for a board on which nothing moves.
    var replayed: LaidOutSheet? { if case let .plane(plane) = self { .plane(plane.replayed()) } else { nil } }

    /// A sheet that is laid out anew takes the count of replays from the one that is on the paper. Without it, the next replay
    /// could look like the last one, and nothing would move.
    func replaying(like last: LaidOutSheet?) -> LaidOutSheet {
        guard case let .plane(plane) = self, case let .plane(last)? = last else { return self }
        return .plane(plane.played(last.plays))
    }
}

/// What the voice is at. An unknown name highlights nothing.
enum PlaneFocus: Equatable, Sendable {
    case eigen, area, basis, kernel, vector(PlaneVector.ID)

    init?(_ board: MathBoard) {
        guard let id = board.focusedID else { return nil }
        switch id {
        case "eigen": self = .eigen
        case "area": self = .area
        case "basis": self = .basis
        case "kernel": self = .kernel
        default:
            guard board.plane.vectors.contains(where: { $0.id == id }) else { return nil }
            self = .vector(id)
        }
    }

    /// The line of numbers that belongs to it.
    var fact: String? {
        switch self {
        case .eigen: PlaneLayout.FactID.eigenvalues
        case .area: PlaneLayout.FactID.determinant
        case .basis: PlaneLayout.FactID.matrix
        case .kernel, .vector: nil
        }
    }
}

extension MatrixFacts {
    /// A few words for what the numbers alone do not say. Short enough for one line beside the plane.
    var note: String? {
        switch eigen {
        case .none: "No line stays put."
        case .lines: nil
        case let .every(factor) where factor.value == 1: "Nothing moves."
        case .every where rank == 0: "Everything lands on 0."
        case .every: "Lines through 0 stay."
        }
    }
}
