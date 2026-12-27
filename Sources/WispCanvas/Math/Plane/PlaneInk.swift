import CoreGraphics
import simd

/// A plane as ink, at any moment of its motion. Everything that stays as it is, and every stroke that moves, is made once.
struct PlaneInk {
    private enum Weight {
        static let grid: CGFloat = 1.15
        static let axis: CGFloat = 1.7
        static let square: CGFloat = 1.5
        static let arrow: CGFloat = 3.1
        static let vector: CGFloat = 2.5
    }

    private enum Shape {
        static let head: CGFloat = 12
        /// A short arrow has a head of this part of its length.
        static let headShare: CGFloat = 0.45
        static let origin: CGFloat = 3.4
        /// How much of an arrow is seen on each side of one that ends on the same point.
        static let rim: CGFloat = 2.1
        /// Arrows closer together than this end on the same point.
        static let same = 1.0
    }

    /// How much ink there is in the lines that move, next to the bare paper.
    private enum Shade { static let grid = 0.37, axis = 0.62 }

    /// Something at one moment, and how much of it is there.
    typealias Moment = (element: InkElement, opacity: CGFloat)

    typealias GridLine = (line: PlaneGrid.Line, stroke: PlaneStroke)

    /// An arrow from the origin that the plane takes along.
    private struct Pointer {
        let start: SIMD2<Double>
        let color: InkColor
        let weight: CGFloat
        let stroke: PlaneStroke
        let isHighlighted: Bool
    }

    /// While these are on their way, the labels of the start are gone and those of the end are not there yet.
    private static let leaving = 0.0 ... 0.12
    private static let coming = 0.86 ... 1.0
    /// When an arrow gets its rim, so that the one that comes to lie over it does not hide it.
    private static let meeting = CGFloat(0.55) ... CGFloat(0.95)

    private let plane: LaidOutPlane
    private let theme: CanvasTheme
    private let motion: PlaneMotion
    private let grid: [GridLine]
    /// From the bottom to the top. `covers` is how many of those above it end where it does.
    private let pointers: [(pointer: Pointer, covers: Int)]
    private let edges: [PlaneStroke]
    /// The grid of the start and the numbers. Nothing that moves is ever under them.
    private let still: [InkElement]
    private let lines: [InkElement]
    private let labels: [(shown: LaidOutPlane.Shown, scrap: InkElement, words: InkElement)]

    init(_ plane: LaidOutPlane, _ theme: CanvasTheme) {
        (self.plane, self.theme, motion) = (plane, theme, PlaneMotion(plane.matrix))
        let paper = PlanePaper(plane: plane, theme: theme)
        grid = PlaneGrid(plane.plane, for: plane.matrix, rank: plane.facts.rank).lines.map { line in
            let (length, sight) = (CGFloat(line.far * 2 * plane.plane.unit), plane.plane.frame.width)
            let weight = line.offset == 0 ? Weight.axis : Weight.grid
            return (line, PlaneStroke(line: length, sight: sight, weight: weight, seed: "\(line.isUpright)\(line.offset)"))
        }
        pointers = Self.pointers(plane, theme)
        edges = ["far", "near"].map { PlaneStroke(arrow: plane.plane.frame.width / 3, weight: Weight.square, seed: $0) }
        still = paper.under(Self.gridPaths(grid, matrix_identity_double2x2, plane.plane, part: 0)) + paper.numbers
        lines = paper.lines
        labels = plane.labels.map { ($0.shown, paper.scrap($0), paper.words($0)) }
    }

    /// Everything from the paper up. `moment` runs from 0 to 1 at an even pace.
    func all(at moment: Double) -> [Moment] { still.map { ($0, 1) } + above(at: moment) }

    /// The end of the motion, for a file.
    var atRest: [InkElement] { elements(at: 1) }

    /// What there is at a fixed moment. A label that is on its way is there or not.
    private func elements(at moment: Double) -> [InkElement] { all(at: moment).filter { $0.opacity > 0.5 }.map(\.element) }

    /// Everything that moves, and what lies over it.
    private func above(at moment: Double) -> [Moment] {
        let part = PlaneMotion.eased(moment)
        let map = motion.map(at: part)
        let whole = { (element: InkElement) -> Moment in (element, 1) }
        let seen = labels.map { (label: $0, opacity: Self.opacity(of: $0.shown, at: moment)) }.filter { $0.opacity > 0 }
        return moving(map, part).map(whole) + seen.map { ($0.label.scrap, $0.opacity) } + lines.map(whole) + arrows(map, part).map(whole)
            + seen.map { ($0.label.words, $0.opacity) }
    }

    /// One frame. It goes on top of `background`, which stays the same while the plane moves.
    func draw(in context: CGContext, at moment: Double) {
        for item in above(at: moment) { item.element.draw(in: context, .init(opacity: item.opacity)) }
    }

    func background(displayScale: CGFloat) -> InkPicture? { InkPicture(of: still, in: plane.size, displayScale: displayScale) }

    /// The drawing at rest, or at a fixed moment.
    func picture(at moment: Double, displayScale: CGFloat) -> InkPicture? {
        InkPicture(of: all(at: moment).filter { $0.opacity > 0.5 }.map(\.element), in: plane.size, displayScale: displayScale)
    }

    static func opacity(of shown: LaidOutPlane.Shown, at moment: Double) -> CGFloat {
        func ramp(_ window: ClosedRange<Double>) -> CGFloat { InkElement.ramp(moment, CGFloat(window.lowerBound) ... CGFloat(window.upperBound)) }
        switch shown {
        case .always: return 1
        case .before: return 1 - ramp(leaving)
        case .after: return ramp(coming)
        }
    }

    // MARK: What moves

    private func element(_ parts: [InkElement.Part]) -> InkElement { InkElement(key: .plot, frame: plane.plane.frame, parts: parts) }

    /// The unit square and the grid.
    private func moving(_ map: simd_double2x2, _ part: Double) -> [InkElement] {
        let paths = Self.gridPaths(grid, map, plane.plane, part: part)
        let square = PlanePaper.square(map, plane.plane)
        let wash = plane.focus == .area ? theme.accent.opacity(0.34) : PlanePaper.wash(theme)
        return [element([
            .fill(square, wash), .fill(paths.cells, theme.paper.mixed(with: theme.ink, by: Shade.grid)),
            .fill(paths.axes, theme.paper.mixed(with: theme.ink, by: Shade.axis)),
            .fill(farEdges(map), theme.apricot.ink),
        ])]
    }

    /// `part` says how much of the way is done.
    static func gridPaths(_ grid: [GridLine], _ map: simd_double2x2, _ plane: PlaneFrame, part: Double) -> (cells: CGPath, axes: CGPath) {
        let (cells, axes) = (CGMutablePath(), CGMutablePath())
        for (line, stroke) in grid where line.presence(at: part) > 0 {
            let ends = line.ends(under: map)
            stroke.add(
                to: line.offset == 0 ? axes : cells, from: plane.place(ends.0), to: plane.place(ends.1), within: plane.frame,
                thickness: line.presence(at: part)
            )
        }
        return (cells, axes)
    }

    /// The two sides of the unit square that are not on an arrow.
    private func farEdges(_ map: simd_double2x2) -> CGPath {
        let path = CGMutablePath()
        let corner = plane.plane.place(map.columns.0 + map.columns.1)
        for (stroke, start) in zip(edges, [map.columns.0, map.columns.1]) {
            stroke.add(to: path, from: plane.plane.place(start), to: corner, within: plane.plane.frame)
        }
        return path
    }

    /// The basis and the vectors. The one that ends up the shortest lies on top, because two of them can come to lie on one line. Of
    /// two that are as long, the basis does.
    private static func pointers(_ plane: LaidOutPlane, _ theme: CanvasTheme) -> [(pointer: Pointer, covers: Int)] {
        let (reach, map, vectors) = (plane.plane.frame.width / 3, plane.matrix.map, plane.board.plane.vectors)
        let others = vectors.filter { $0.basisIndex == nil }.map { vector in
            let stroke = PlaneStroke(arrow: reach, weight: Weight.vector, seed: vector.id)
            return Pointer(start: vector.point, color: theme.ink, weight: Weight.vector, stroke: stroke, isHighlighted: plane.focus == .vector(vector.id))
        }
        let basis = [(SIMD2(1.0, 0), theme.coral.tint), (SIMD2(0, 1), theme.sage.ink)].enumerated().map { index, arrow in
            let stroke = PlaneStroke(arrow: reach, weight: Weight.arrow, seed: "basis\(index)")
            let isNamed = vectors.contains { $0.basisIndex == index && plane.focus == .vector($0.id) }
            return Pointer(start: arrow.0, color: arrow.1, weight: Weight.arrow, stroke: stroke, isHighlighted: isNamed || plane.focus == .basis)
        }
        let all = (others + basis).enumerated().map { (order: $0, pointer: $1, end: map * $1.start) }
            .sorted { (-simd_length($0.end), $0.order) < (-simd_length($1.end), $1.order) }
        return all.enumerated().map { place, item in
            (item.pointer, all.dropFirst(place + 1).filter { simd_distance($0.end, item.end) * plane.plane.unit < Shape.same }.count)
        }
    }

    private func arrows(_ map: simd_double2x2, _ part: Double) -> [InkElement] {
        let origin = CGPath(ellipseIn: CGRect(center: plane.plane.place(.zero), size: CGSize(width: Shape.origin * 2, height: Shape.origin * 2)), transform: nil)
        return pointers.map { arrow($0.pointer, rim: CGFloat($0.covers) * Shape.rim * 2 * InkElement.ramp(part, Self.meeting), map) } + [element([.fill(origin, theme.ink)])]
    }

    /// `rim` is how much wider it is than its weight.
    private func arrow(_ pointer: Pointer, rim: CGFloat, _ map: simd_double2x2) -> InkElement {
        let (start, end, frame) = (plane.plane.place(.zero), plane.plane.place(map * pointer.start), plane.plane.frame)
        let length = start.distance(to: end)
        let path = CGMutablePath()
        pointer.stroke.add(to: path, from: start, to: end, within: frame, thickness: 1 + rim / pointer.weight)
        let band = pointer.isHighlighted ? [InkElement.Part.fill(PlanePaper.band(from: start, to: end, within: frame), theme.accent.opacity(0.3))] : []
        guard length > 1, frame.contains(end) else { return element(band + [.fill(path, pointer.color)]) }
        let back = end.moved(toward: start, by: 0.5)
        let head = MathPen(scale: max(1, pointer.weight / MathPen.line * 0.8)).head(at: end, from: back, length: min(Shape.head, length * Shape.headShare))
        return element(band + [.fill(path, pointer.color)] + head.map { .pen($0.widened(by: rim), pointer.color) })
    }
}
