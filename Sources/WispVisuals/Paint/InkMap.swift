import CoreGraphics
import WispCanvas

/// Where the lines of a picture run, to ask quickly how much of them lies in some frame.
struct InkMap: Sendable {
    private struct Piece: Sendable {
        let from: CGPoint, to: CGPoint
    }

    private struct Cell: Hashable, Sendable {
        let column: Int, row: Int
    }

    private static let side: CGFloat = 24

    private var cells: [Cell: [Piece]] = [:]
    private var dots: [CGPoint] = []

    init(_ marks: [InkMark] = []) { add(marks) }

    mutating func add(_ marks: [InkMark]) {
        for mark in marks {
            let course = mark.course
            for (from, to) in zip(course, course.dropFirst()) { add(from, to) }
            dots += mark.dots
        }
    }

    func adding(_ other: [InkMark]) -> InkMap {
        var next = self
        next.add(other)
        return next
    }

    private mutating func add(_ from: CGPoint, _ to: CGPoint) {
        let count = max(1, Int((from.gap(to: to) / (Self.side / 2)).rounded(.up)))
        guard count < 1000 else { return }
        for step in 0 ..< count {
            let piece = Piece(from: from.mixed(to, CGFloat(step) / CGFloat(count)), to: from.mixed(to, CGFloat(step + 1) / CGFloat(count)))
            cells[Self.cell(piece.from.mixed(piece.to, 0.5)), default: []].append(piece)
        }
    }

    private static func cell(_ point: CGPoint) -> Cell {
        Cell(column: Int((point.x / side).rounded(.down)), row: Int((point.y / side).rounded(.down)))
    }

    /// Points of line in a frame. A dot counts as much as its width.
    func length(in frame: CGRect) -> CGFloat {
        guard !frame.isEmpty else { return 0 }
        let (first, last) = (Self.cell(CGPoint(x: frame.minX - Self.side, y: frame.minY - Self.side)), Self.cell(CGPoint(x: frame.maxX + Self.side, y: frame.maxY + Self.side)))
        var total: CGFloat = 0
        for column in first.column ... last.column {
            for row in first.row ... last.row {
                for piece in cells[Cell(column: column, row: row)] ?? [] { total += StageRoom.length(from: piece.from, to: piece.to, in: frame) }
            }
        }
        return total + CGFloat(dots.filter(frame.insetBy(dx: -4, dy: -4).contains).count) * 10
    }
}

extension CGPoint {
    func gap(to other: CGPoint) -> CGFloat { hypot(other.x - x, other.y - y) }
    func mixed(_ other: CGPoint, _ part: CGFloat) -> CGPoint { CGPoint(x: x + (other.x - x) * part, y: y + (other.y - y) * part) }
    var isFinite: Bool { x.isFinite && y.isFinite }
}
