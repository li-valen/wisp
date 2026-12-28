import CoreGraphics
import simd

/// What is on a plane and does not move: the grid it started from, the lines that stay, the labels and the numbers.
struct PlanePaper {
    private enum Metrics {
        static let line: CGFloat = 2.3
        static let quiet: CGFloat = 1.6
        static let dot: CGFloat = 2.2
        static let dotGap: CGFloat = 9.5
        /// How wide the highlighter is on a line that the voice is at.
        static let band: CGFloat = 17
        /// The highlighter along a whole line is laid down by hand: it begins and ends inside of the squares, a little rounder than it is wide.
        static let marker = StageStroke.Grip(weight: 15, wobble: 1.4, entry: 0.72, exit: 0.66, taper: 12)
        static let markerAir: CGFloat = 9, markerInk = 0.42
        /// Bare paper around the letters of a label.
        static let halo: CGFloat = 2.5
        static let quietHead: CGFloat = 9
        /// How much ink there is in the hairlines of the start.
        static let startInk = 0.15
        static let startAxisInk = 0.27
    }

    let plane: LaidOutPlane
    let theme: CanvasTheme

    private var frame: PlaneFrame { plane.plane }

    private func element(_ parts: [InkElement.Part]) -> InkElement { InkElement(key: .axis, frame: frame.frame, parts: parts) }

    /// The marker on the image of the unit square, and half as strong on the square itself.
    static func wash(_ theme: CanvasTheme) -> InkColor { theme.apricot.tint.opacity(theme.washStrength * 1.7) }
    private var quietWash: InkColor { theme.apricot.tint.opacity(theme.washStrength * 0.85) }

    // MARK: The start

    /// The grid with nothing done to it, as hairlines that stay behind.
    func under(_ grid: (cells: CGPath, axes: CGPath)) -> [InkElement] {
        [element([
            .fill(Self.square(matrix_identity_double2x2, frame), quietWash),
            .fill(grid.cells, theme.paper.mixed(with: theme.ink, by: Metrics.startInk)),
            .fill(grid.axes, theme.paper.mixed(with: theme.ink, by: Metrics.startAxisInk)),
        ])]
    }

    /// The image of the unit square, as far as it is in sight.
    static func square(_ map: simd_double2x2, _ plane: PlaneFrame) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: [.zero, map.columns.0, map.columns.0 + map.columns.1, map.columns.1].map(plane.place))
        path.closeSubpath()
        return path.intersection(CGPath(rect: plane.frame, transform: nil), using: .winding)
    }

    // MARK: Lines that stay

    /// The directions that stay on their lines and the vectors as they were, over the highlighter of the voice.
    var lines: [InkElement] {
        let facts = plane.facts
        let isFlat = facts.rank == 1
        let washes = facts.eigenlines.filter { plane.focus == .eigen || (plane.focus == .kernel && isFlat && $0.factor.value == 0) }.map { line in
            InkElement.Part.fill(marker(along: line.direction), theme.lilac.tint.opacity(Metrics.markerInk))
        }
        let solid = isFlat ? [facts.image].compactMap { $0 } : facts.eigenlines.map(\.direction)
        let dotted = isFlat ? [facts.kernel].compactMap { $0 } : []
        let strokes = solid.enumerated().map { index, direction in InkElement.Part.fill(across(direction, seed: "line\(index)"), theme.lilac.ink) }
        return [element(washes + strokes + dotted.map { .fill(dots($0), theme.lilac.ink) })] + plane.board.plane.vectors.map(before)
    }

    /// In the color of the line that it belongs to.
    private func marker(along direction: SIMD2<Double>) -> CGPath {
        let ends = frame.ends(of: direction), air = Metrics.markerAir / max(ends.0.distance(to: ends.1), 1)
        return StageStroke.line([ends.0.moved(toward: ends.1, by: air), ends.1.moved(toward: ends.0, by: air)], Metrics.marker, seed: "marker").path()
    }

    private func across(_ direction: SIMD2<Double>, seed: String) -> CGPath {
        let (path, ends) = (CGMutablePath(), frame.ends(of: direction))
        PlaneStroke(line: ends.0.distance(to: ends.1), weight: Metrics.line, wobble: 0.5, seed: seed).add(to: path, from: ends.0, to: ends.1, within: frame.frame)
        return path
    }

    /// Dots at even distances from the origin, none of them cut.
    private func dots(_ direction: SIMD2<Double>) -> CGPath {
        let (path, ends, middle) = (CGMutablePath(), frame.ends(of: direction), frame.place(.zero))
        let length = middle.distance(to: ends.0)
        for index in 1 ... max(1, Int((length - Metrics.dot) / Metrics.dotGap)) {
            for end in [ends.0, ends.1] {
                let place = middle.moved(toward: end, by: CGFloat(index) * Metrics.dotGap / max(length, 1))
                path.addEllipse(in: CGRect(center: place, size: CGSize(width: Metrics.dot * 2, height: Metrics.dot * 2)))
            }
        }
        return path
    }

    /// A vector where it was, thinner than its image.
    private func before(_ vector: PlaneVector) -> InkElement {
        let (path, start, end) = (CGMutablePath(), frame.place(.zero), frame.place(vector.point))
        let length = start.distance(to: end)
        PlaneStroke(arrow: length, weight: Metrics.quiet, seed: "before" + vector.id).add(to: path, from: start, to: end, within: frame.frame)
        guard length > 1, frame.frame.contains(end) else { return element([.fill(path, theme.softInk)]) }
        let head = MathPen(scale: 0.8).head(at: end, from: end.moved(toward: start, by: 0.5), length: min(Metrics.quietHead, length * 0.45))
        return element([.fill(path, theme.softInk)] + head.map { .pen($0, theme.softInk) })
    }

    /// The highlighter along a line, cut where the plane ends.
    static func band(from start: CGPoint, to end: CGPoint, within frame: CGRect) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: [start, end])
        let band = path.copy(strokingWithWidth: Metrics.band, lineCap: .round, lineJoin: .round, miterLimit: 1)
        return band.intersection(CGPath(rect: frame, transform: nil), using: .winding)
    }

    // MARK: Words and numbers

    func color(_ tint: LaidOutPlane.Tint) -> InkColor {
        switch tint {
        case .ink: theme.ink
        case .soft: theme.softInk
        case .note: theme.apricot.ink
        case .first: theme.coral.ink
        case .second: theme.sage.ink
        case .line: theme.lilac.ink
        }
    }

    func words(_ label: LaidOutPlane.Label) -> InkElement {
        let corner = CGPoint(x: label.frame.midX - label.text.size.width / 2, y: label.frame.midY - label.text.size.height / 2)
        return InkElement(key: .plot, frame: label.frame, parts: [.text(label.text, at: corner, scale: 1, color(label.tint))])
    }

    /// The bare paper around the letters of a label, which keeps the grid off them. Arrows and other lines run over it.
    func scrap(_ label: LaidOutPlane.Label) -> InkElement {
        let corner = CGPoint(x: label.frame.midX - label.text.size.width / 2, y: label.frame.midY - label.text.size.height / 2)
        var move = CGAffineTransform(translationX: corner.x, y: corner.y)
        let halo = LetterHalo.path(around: label.text, scale: 1, named: "plane " + label.source, Metrics.halo).copy(using: &move) ?? CGMutablePath()
        return InkElement(key: .plot, frame: label.frame, parts: [.fill(halo, theme.paper)])
    }

    /// What Wisp worked out. The line that belongs to what the voice is at has the ring of a focused line of math.
    var numbers: [InkElement] {
        let elements = plane.lines.map { line in
            InkElement(key: .node(line.id), frame: line.frame, parts: line.layers.map { .text($0.text, at: $0.corner, scale: 1, color($0.tint)) })
        }
        guard let focused = plane.lines.first(where: { $0.id == plane.focus?.fact }) else { return elements }
        let marks = MathPen(scale: 1).highlight(
            focused.id, around: focused.frame, frame: focused.frame, room: CGSize(width: 9, height: 4), host: .node(focused.id), theme: theme
        )
        return [marks.wash] + elements + [marks.ring]
    }
}
