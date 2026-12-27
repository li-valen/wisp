import CoreGraphics
import simd
import WispMath

/// Turns a matrix into a picture's geometry. A pure function of its input, so it can run off the main thread.
///
/// The plane is a square, and what Wisp worked out stands beside it, or below on a narrow board. The sheet only depends on its
/// room, so a new matrix changes what is on the paper and never the paper.
public enum PlaneLayout {
    enum FactID { static let matrix = "matrix", determinant = "determinant", trace = "trace", eigenvalues = "eigenvalues", note = "note" }

    private enum Metrics {
        static let largestSide: CGFloat = 460
        /// Between the plane and the numbers.
        static let gap: CGFloat = 28
        /// The least width of the numbers when they are beside the plane, and their least height below it.
        static let column: CGFloat = 150
        static let band: CGFloat = 118
        /// The least number of units from the middle to an edge.
        static let leastReach = 2.6
        /// How much further than the images the plane goes, for the labels at their tips.
        static let air = 1.19
        /// A vector further away than this many times the images of the basis is cut at the edge. The rest would be too small.
        static let farthest = 2.5
        /// The least distance between two lines of the grid at the start, in points.
        static let leastCell = 20.0
        static let mostLines = 16
        /// When the lines come closer together than this, only those are drawn that were in sight at the start. More of them
        /// would be a gray smear.
        static let densest = 6.0
    }

    public static func layout(_ board: MathBoard, in size: CGSize) -> LaidOutPlane {
        let matrix = board.plane.matrix ?? Matrix2(PlaneNumber(1), PlaneNumber(0), PlaneNumber(0), PlaneNumber(1))
        let facts = matrix.facts
        let area = Page(size: size, title: board.title).area
        let beside = min(area.height, area.width - Metrics.gap - Metrics.column, Metrics.largestSide)
        let below = min(area.height - Metrics.gap - Metrics.band, area.width, Metrics.largestSide)
        let side = max(beside, below, 0).rounded(.down)
        let isBeside = beside >= below
        let square = CGRect(origin: area.origin, size: CGSize(width: side, height: side))
        let plane = frame(square, for: matrix, board.plane.vectors)
        let room = isBeside
            ? CGRect(x: square.maxX + Metrics.gap, y: square.minY, width: area.maxX - square.maxX - Metrics.gap, height: side)
            : CGRect(x: area.minX, y: square.maxY + Metrics.gap, width: area.width, height: Metrics.band)
        let isEmpty = side < 1 || board.plane.matrix == nil
        let bottom = square.maxY + (isBeside ? 0 : Metrics.gap + Metrics.band) + Page.margin(for: size)
        let sheet = CGSize(width: size.width, height: min(size.height, bottom.rounded(.up)))
        return LaidOutPlane(
            board: board, size: isEmpty ? size : sheet, room: size, plane: plane, matrix: matrix, facts: facts,
            labels: isEmpty ? [] : PlaneLabels(plane: plane, matrix: matrix, facts: facts, vectors: board.plane.vectors).all,
            lines: isEmpty ? [] : PlaneFacts(matrix: matrix, facts: facts).placed(in: room, isBeside: isBeside), plays: 0
        )
    }

    // MARK: The view

    /// As many units as it takes to keep the images in sight.
    private static func frame(_ square: CGRect, for matrix: Matrix2, _ vectors: [PlaneVector]) -> PlaneFrame {
        let map = matrix.map
        let near = [SIMD2(1.0, 1), map.columns.0, map.columns.1, map.columns.0 + map.columns.1].map(extent).max() ?? 1
        let ends = vectors.flatMap { [$0.point, map * $0.point] }.map(extent).filter { $0 <= near * Metrics.farthest }
        let wanted = max(Metrics.leastReach, max(near, ends.max() ?? 0) * Metrics.air)
        let half = max(Double(square.width) / 2, 1)
        let step = [1.0, 2, 5, 10, 20, 50].first { half / wanted * $0 >= Metrics.leastCell } ?? 100
        let reach = clear(wanted, step: step)
        // A plane that shrinks still has to fill the square, as far as that takes no more lines than one can tell apart.
        let widest = max(simd_length(map.columns.0), simd_length(map.columns.1), 0.01)
        let distance = abs(map.determinant) / widest * step * half / reach
        let isDense = matrix.facts.rank == 2 && distance < Metrics.densest
        let needed = isDense ? 0 : reach * 2.0.squareRoot() / max(shrinking(map), 0.01) / step
        let lines = min(max(needed, reach / step) + 1, Double(Metrics.mostLines))
        return PlaneFrame(frame: square, reach: reach, step: step, lines: max(Int(lines), Int(reach / step) + 1))
    }

    /// How far it is from the axes.
    private static func extent(_ point: SIMD2<Double>) -> Double { max(abs(point.x), abs(point.y)) }

    /// No line of the grid runs right along the edge.
    private static func clear(_ reach: Double, step: Double) -> Double {
        let (cells, least) = ((reach / step).rounded(.down), 0.22)
        return reach / step - cells < least ? (cells + least) * step : reach
    }

    /// The factor of the direction that a map shrinks the most.
    private static func shrinking(_ map: simd_double2x2) -> Double {
        let square = map.transpose * map
        let (half, gap) = ((square[0, 0] + square[1, 1]) / 2, (square[0, 0] - square[1, 1]) / 2)
        return max(half - (gap * gap + square[0, 1] * square[0, 1]).squareRoot(), 0).squareRoot()
    }
}

extension PlaneVector {
    var point: SIMD2<Double> { [x.value, y.value] }
}
