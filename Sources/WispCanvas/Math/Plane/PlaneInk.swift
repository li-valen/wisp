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
    }

    /// How much ink there is in the lines that move, next to the bare paper.
    private enum Shade { static let grid = 0.37, axis = 0.62 }

    /// Something at one moment, and how much of it is there.
    typealias Moment = (element: InkElement, opacity: CGFloat)

    /// While these are on their way, the labels of the start are gone and those of the end are not there yet.
    private static let leaving = 0.0 ... 0.12
    private static let coming = 0.86 ... 1.0

    private let plane: LaidOutPlane
    private let theme: CanvasTheme
    private let motion: PlaneMotion
    private let grid: [(offset: Double, isUpright: Bool, stroke: PlaneStroke)]
    private let arrows: [PlaneStroke]
    private let edges: [PlaneStroke]
    /// The grid of the start and the numbers. Nothing that moves is ever under them.
    private let still: [InkElement]
    private let lines: [InkElement]
    private let labels: [(shown: LaidOutPlane.Shown, scrap: InkElement, words: InkElement)]

    init(_ plane: LaidOutPlane, _ theme: CanvasTheme) {
        (self.plane, self.theme, motion) = (plane, theme, PlaneMotion(plane.matrix))
        let paper = PlanePaper(plane: plane, theme: theme)
        let extent = CGFloat(plane.plane.unit * plane.plane.step) * CGFloat(plane.plane.lines) * 2
        grid = [true, false].flatMap { isUpright in
            (-plane.plane.lines ... plane.plane.lines).map { index in
                let weight = index == 0 ? Weight.axis : Weight.grid
                return (Double(index) * plane.plane.step, isUpright, PlaneStroke(line: extent, weight: weight, seed: "\(isUpright)\(index)"))
            }
        }
        let reach = plane.plane.frame.width / 3
        arrows = ["basis0", "basis1"].map { PlaneStroke(arrow: reach, weight: Weight.arrow, seed: $0) }
            + plane.board.plane.vectors.map { PlaneStroke(arrow: reach, weight: Weight.vector, seed: $0.id) }
        edges = ["far", "near"].map { PlaneStroke(arrow: reach, weight: Weight.square, seed: $0) }
        still = paper.under(Self.gridPaths(grid, matrix_identity_double2x2, plane.plane)) + paper.numbers
        lines = paper.lines
        labels = plane.labels.map { ($0.shown, paper.scrap($0), paper.words($0)) }
    }

    /// Everything from the paper up. `moment` runs from 0 to 1 at an even pace.
    func all(at moment: Double) -> [Moment] { still.map { ($0, 1) } + above(at: moment) }

    /// Everything that moves, and what lies over it.
    private func above(at moment: Double) -> [Moment] {
        let map = motion.map(at: PlaneMotion.eased(moment))
        let whole = { (element: InkElement) -> Moment in (element, 1) }
        let seen = labels.map { (label: $0, opacity: Self.opacity(of: $0.shown, at: moment)) }.filter { $0.opacity > 0 }
        return moving(map).map(whole) + seen.map { ($0.label.scrap, $0.opacity) } + lines.map(whole) + pointers(map).map(whole)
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
    private func moving(_ map: simd_double2x2) -> [InkElement] {
        let paths = Self.gridPaths(grid, map, plane.plane)
        let square = PlanePaper.square(map, plane.plane)
        let wash = plane.focus == .area ? theme.accent.opacity(0.34) : PlanePaper.wash(theme)
        return [element([
            .fill(square, wash), .fill(paths.cells, theme.paper.mixed(with: theme.ink, by: Shade.grid)),
            .fill(paths.axes, theme.paper.mixed(with: theme.ink, by: Shade.axis)),
            .fill(farEdges(map), theme.apricot.ink),
        ])]
    }

    static func gridPaths(
        _ grid: [(offset: Double, isUpright: Bool, stroke: PlaneStroke)], _ map: simd_double2x2, _ plane: PlaneFrame
    ) -> (cells: CGPath, axes: CGPath) {
        let (cells, axes) = (CGMutablePath(), CGMutablePath())
        let far = Double(plane.lines) * plane.step
        for line in grid {
            let ends = [-far, far].map { plane.place(map * (line.isUpright ? SIMD2(line.offset, $0) : SIMD2($0, line.offset))) }
            line.stroke.add(to: line.offset == 0 ? axes : cells, from: ends[0], to: ends[1], within: plane.frame)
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

    /// The images of the vectors and of the basis, which lies on top.
    private func pointers(_ map: simd_double2x2) -> [InkElement] {
        let vectors = plane.board.plane.vectors
        let columns = [(map.columns.0, theme.coral.tint), (map.columns.1, theme.sage.ink)]
        let basis = zip(arrows, columns).map { arrow($0, to: $1.0, $1.1, Weight.arrow, plane.focus == .basis) }
        // Where both point the same way in the end, the shorter one has to lie on top.
        let isFirstOnTop = simd_length_squared(plane.matrix.map.columns.0) < simd_length_squared(plane.matrix.map.columns.1)
        let images = zip(arrows.dropFirst(2), vectors).map { arrow($0, to: map * $1.point, theme.ink, Weight.vector, plane.focus == .vector($1.id)) }
        let origin = CGPath(ellipseIn: CGRect(center: plane.plane.place(.zero), size: CGSize(width: Shape.origin * 2, height: Shape.origin * 2)), transform: nil)
        return images + (isFirstOnTop ? basis.reversed() : basis) + [element([.fill(origin, theme.ink)])]
    }

    private func arrow(_ stroke: PlaneStroke, to tip: SIMD2<Double>, _ color: InkColor, _ weight: CGFloat, _ isHighlighted: Bool) -> InkElement {
        let (start, end, frame) = (plane.plane.place(.zero), plane.plane.place(tip), plane.plane.frame)
        let length = start.distance(to: end)
        let path = CGMutablePath()
        stroke.add(to: path, from: start, to: end, within: frame)
        let wash = isHighlighted ? [InkElement.Part.fill(PlanePaper.band(from: start, to: end, within: frame), theme.accent.opacity(0.3))] : []
        guard length > 1, frame.contains(end) else { return element(wash + [.fill(path, color)]) }
        let back = end.moved(toward: start, by: 0.5)
        let head = MathPen(scale: max(1, weight / MathPen.line * 0.8)).head(at: end, from: back, length: min(Shape.head, length * Shape.headShare))
        return element(wash + [.fill(path, color)] + head.map { .pen($0, color) })
    }
}
