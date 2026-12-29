import CoreGraphics
import simd

/// Something on a board that a question can be about, with the name that Claude knows it by.
public struct BoardPart: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// `id` is what the draw line named it.
        case node, object
        /// `id` is the number of the line.
        case line
        /// These have no id, only their text.
        case item(column: String), bar, dot
        /// Something that Wisp worked out for a plane. Claude did not write it, so `text` says in words what it is.
        case figure
        /// Between two nodes or objects.
        case link(from: String, to: String)
    }

    public let kind: Kind
    public let id: String
    /// As Claude wrote it.
    public let text: String
    /// Where it is on the sheet, in points from the top left corner.
    public let frame: CGRect
    /// Whoever goes around one of these places means this part.
    public let middles: [CGPoint]
    /// The words that stand on the board for it. Nil if that is `text`, and empty if none do.
    public internal(set) var label: String?
    /// The piece of it that a line around it goes around. Nil for all of it. A curve is long, so there it is only its name.
    var spot: CGRect?

    /// What somebody would call it.
    public var name: String { label ?? text }
    public var outline: CGRect { spot ?? frame }

    /// Whether it is the same thing, also if it has moved or got other words since.
    public func isSame(as other: BoardPart) -> Bool { kind == other.kind && id == other.id && (!id.isEmpty || text == other.text) }
}

public extension LaidOutSheet {
    /// What is on the board, in the order of its arrival. Links are last, because whoever goes around two nodes means the nodes.
    var parts: [BoardPart] {
        switch self {
        case let .ink(board): return board.parts
        case let .lines(board): return board.parts
        case let .diagram(board): return board.parts
        case let .plane(board): return board.parts
        case let .text(board): return board.parts
        }
    }
}

private extension LaidOutBoard {
    var parts: [BoardPart] {
        nodes.map { BoardPart(.node, id: $0.id, $0.text, $0.frame) }
            + columns.flatMap { column in
                column.items.map { BoardPart(.item(column: LabelVoice.unmarked(column.title?.text ?? "")), $0.label.text, $0.frame) }
            }
            + bars.map { BoardPart(.bar, $0.label.text, $0.frame.union($0.label.frame), middles: [$0.frame.center, $0.label.frame.center]) }
            + (plot.map { plot in plot.dots.compactMap { Self.part(for: $0, radius: plot.dotRadius) } } ?? [])
            + edges.filter { !$0.isExpected }.map { edge in
                let route = edge.curve.points()
                let middle = edge.label?.frame.center ?? route[route.count / 2]
                return BoardPart(.link(from: edge.from, to: edge.to), edge.label?.text ?? "", edge.curve.bounds, middles: [middle])
            }
    }

    /// A dot without a label has no name to call it by.
    private static func part(for dot: Plot.Dot, radius: CGFloat) -> BoardPart? {
        dot.label.map { label in
            BoardPart(.dot, label.text, CGRect(center: dot.center, size: CGSize(width: radius * 2, height: radius * 2)), middles: [dot.center])
        }
    }
}

private extension LaidOutMathBoard {
    /// A line is meant by a loop around any piece of it, or around the reason next to it.
    var parts: [BoardPart] {
        rows.map { row in
            let pieces = [row.math] + (row.note.map { [$0.frame] } ?? [])
            return BoardPart(
                .line, id: row.id, board.lines.first { $0.id == row.id }?.latex ?? "", pieces.reduce(.null) { $0.union($1) },
                middles: pieces.flatMap(Self.middles)
            )
        }
    }

    /// Close enough together that no loop fits between two of them.
    private static func middles(of piece: CGRect) -> [CGPoint] {
        let gap: CGFloat = 10
        return stride(from: piece.minX + gap / 2, to: max(piece.maxX, piece.minX + gap), by: gap).map { CGPoint(x: $0, y: piece.midY) }
    }
}

private extension LaidOutDiagram {
    var parts: [BoardPart] {
        objects.map { BoardPart(.object, id: $0.id, $0.latex, $0.frame) } + arrows.map { arrow in
            let middle = arrow.route.point(at: arrow.route.length / 2)
            return BoardPart(
                .link(from: arrow.id.from, to: arrow.id.to), arrow.id.latex, arrow.route.points.bounds,
                middles: [arrow.label?.frame.center ?? middle]
            )
        }
    }
}

private extension LaidOutPlane {
    /// The numbers beside the plane, and what a label or the tip of an arrow stands for once the plane is still. The labels of the start
    /// are gone by then, and the numbers on the axes mean nothing by themselves.
    var parts: [BoardPart] {
        lines.map { BoardPart(.figure, id: $0.id, $0.id == PlaneLayout.FactID.note ? facts.note ?? "" : "the " + $0.id, $0.frame) }
            + labels.filter { $0.shown != .before }.compactMap(part)
    }

    private func part(for label: Label) -> BoardPart? {
        func part(_ words: String, tip: SIMD2<Double>? = nil) -> BoardPart {
            let tips = tip.map { [plane.place($0)] } ?? []
            return BoardPart(.figure, id: label.id, words, label.frame, middles: [label.frame.center] + tips.filter(plane.frame.contains))
        }
        let map = matrix.map
        for vector in board.plane.vectors {
            if label.id == "vector " + vector.id { return part(Self.words(for: vector), tip: vector.point) }
            if label.id == "image " + vector.id { return part("the image of " + Self.words(for: vector), tip: map * vector.point) }
        }
        switch label.id {
        case "basis0": return part("the image of (1, 0)", tip: map.columns.0)
        case "basis1": return part("the image of (0, 1)", tip: map.columns.1)
        case "area": return part("the image of the unit square")
        case "image": return part("the line of the image")
        case "kernel": return part(labels.contains { $0.id == "image" } ? "the line of the kernel" : "the line that is both image and kernel")
        default:
            guard let line = facts.eigenlines.enumerated().first(where: { label.id == "line\($0.offset)" })?.element else { return nil }
            return part("the eigenline for \(line.factor.latex)")
        }
    }

    private static func words(for vector: PlaneVector) -> String {
        "the vector " + (vector.label.isEmpty ? "(\(vector.x.text), \(vector.y.text))" : ReplySplitter.quoted(vector.label))
    }
}

private extension BoardPart {
    init(_ kind: Kind, id: String = "", _ text: String, _ frame: CGRect, middles: [CGPoint]? = nil) {
        self.init(kind: kind, id: id, text: LabelVoice.unmarked(text), frame: frame, middles: middles ?? [frame.center])
    }
}
