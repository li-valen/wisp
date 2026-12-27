import CoreGraphics
import simd

/// A plane as ink, at any moment of its motion. Everything that stays as it is, and every stroke that moves, is made once.
struct PlaneInk {
    private enum Weight {
        static let start: CGFloat = 0.9
        static let grid: CGFloat = 1.15
        static let axis: CGFloat = 1.7
        static let square: CGFloat = 1.5
        static let line: CGFloat = 2.3
        static let arrow: CGFloat = 3.1
        static let vector: CGFloat = 2.5
        static let quiet: CGFloat = 1.5
    }

    private enum Shape {
        static let head: CGFloat = 12
        /// A short arrow has a head of this part of its length.
        static let headShare: CGFloat = 0.45
        static let origin: CGFloat = 3.4
        /// The dots of the line that goes to zero.
        static let dot: CGFloat = 2.1
        static let dotGap: CGFloat = 9.5
        /// How wide the highlighter is on a line that the voice is at.
        static let wash: CGFloat = 17
        /// How far the marker of the unit square lies off its true place, as if it was put down first.
        static let slip = CGPoint(x: 1.1, y: 1.4)
        static let halo: CGFloat = 5
    }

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
    private let under: [InkElement]
    private let lines: [InkElement]
    private let numbers: [InkElement]
    private let labels: [(label: LaidOutPlane.Label, element: InkElement)]

    init(_ plane: LaidOutPlane, _ theme: CanvasTheme) {
        (self.plane, self.theme, motion) = (plane, theme, PlaneMotion(plane.matrix))
        let paper = PlanePaper(plane: plane, theme: theme)
        let extent = CGFloat(plane.plane.unit * plane.plane.step) * CGFloat(plane.plane.lines) * 2
        grid = [true, false].flatMap { isUpright in
            (-plane.plane.lines ... plane.plane.lines).map { index in
                let weight = index == 0 ? Weight.axis : Weight.grid
                return (Double(index) * plane.plane.step, isUpright, PlaneStroke(length: extent, weight: weight, seed: "\(isUpright)\(index)"))
            }
        }
        let reach = plane.plane.frame.width / 3
        arrows = [Weight.arrow, Weight.arrow].enumerated().map { PlaneStroke(length: reach, weight: $1, isTapered: true, seed: "basis\($0)") }
            + plane.board.plane.vectors.map { PlaneStroke(length: reach, weight: Weight.vector, isTapered: true, seed: $0.id) }
        edges = ["far", "near"].map { PlaneStroke(length: reach, weight: Weight.square, seed: $0) }
        under = paper.under(Self.gridPaths(grid, matrix_identity_double2x2, plane.plane))
        lines = paper.lines
        numbers = paper.numbers
        labels = plane.labels.map { ($0, paper.label($0)) }
    }

    /// Everything from the paper up. `moment` runs from 0 to 1 at an even pace.
    func moments(at moment: Double) -> [Moment] {
        let map = motion.map(at: PlaneMotion.eased(moment))
        let still = { (element: InkElement) -> Moment in (element, 1) }
        let words = labels.compactMap { label, element -> Moment? in
            let opacity = Self.opacity(of: label.shown, at: moment)
            return opacity > 0 ? (element, opacity) : nil
        }
        return under.map(still) + moving(map).map(still) + lines.map(still) + pointers(map).map(still) + words + numbers.map(still)
    }

    func draw(in context: CGContext, at moment: Double) {
        for item in moments(at: moment) { item.element.draw(in: context, .init(opacity: item.opacity)) }
    }

    /// The drawing at rest, or at a fixed moment.
    func picture(at moment: Double, displayScale: CGFloat) -> InkPicture? {
        InkPicture(of: moments(at: moment).filter { $0.opacity > 0.5 }.map(\.element), in: plane.size, displayScale: displayScale)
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
        let isHighlighted = plane.focus == .area
        let wash = isHighlighted ? theme.accent.opacity(0.34) : theme.apricot.tint.opacity(PlanePaper.wash(theme).image)
        let line = theme.paper.mixed(with: theme.ink, by: PlanePaper.wash(theme).grid)
        return [element([
            .fill(square, wash), .fill(paths.cells, line), .fill(paths.axes, theme.paper.mixed(with: theme.ink, by: 0.62)),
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
        let basis = zip(arrows, [(map.columns.0, theme.coral.tint), (map.columns.1, theme.sage.ink)]).map { arrow($0, to: $1.0, $1.1, Weight.arrow, plane.focus == .basis) }
        let images = zip(arrows.dropFirst(2), vectors).map { arrow($0, to: map * $1.point, theme.ink, Weight.vector, plane.focus == .vector($1.id)) }
        let origin = CGPath(ellipseIn: CGRect(center: plane.plane.place(.zero), size: CGSize(width: Shape.origin * 2, height: Shape.origin * 2)), transform: nil)
        return images + basis + [element([.fill(origin, theme.ink)])]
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
