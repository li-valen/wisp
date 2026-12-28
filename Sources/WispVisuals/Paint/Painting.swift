import CoreGraphics
import WispCanvas

/// The painters of a stage with the paper they draw on. Everything about a figure is asked of its own plot, and of the first painter that has an answer.
struct Painting: Sendable {
    let painters: [any StagePainter]
    let brush: Brush
    /// The same for the second plot, if the board has one.
    let lower: Brush?

    /// How strongly one still sees where a linear map found something.
    private static let before: CGFloat = 0.36

    func brush(of figure: Figure) -> Brush { figure.isBelow ? lower ?? brush : brush }

    func ground(_ frame: StageFrame) -> [InkMark] {
        ([brush] + (lower.map { [$0] } ?? [])).flatMap { brush in painters.lazy.compactMap { $0.ground(frame, brush) }.first ?? [] }
    }

    /// Its lines and fills without its name.
    func marks(_ figure: Figure) -> [InkMark] {
        let brush = brush(of: figure)
        return painters.lazy.compactMap { $0.marks(figure, brush) }.first ?? []
    }

    /// Where a matrix found it. An arrow that only got longer lies on what it was, and its painter marks the old tip.
    func found(_ figure: Figure) -> [InkMark] {
        guard !figure.hasGrown else { return [] }
        return figure.before.map { marks(figure.named("", form: $0, before: nil)).map { $0.faded(Self.before) } } ?? []
    }

    func spots(_ figure: Figure) -> [CGPoint] {
        let brush = brush(of: figure)
        return brush.room.points(painters.lazy.compactMap { $0.labelSpots(figure, brush) }.first ?? figure.form.labelSpots(in: brush.room))
    }

    func places(_ figure: Figure) -> [CGPoint] {
        let brush = brush(of: figure)
        // The first painter that says anything about a name decides about it.
        let decides = painters.first { $0.labelPlaces(figure, brush) != nil || $0.labelSpots(figure, brush) != nil }
        return brush.room.points(decides?.labelPlaces(figure, brush) ?? [])
    }

    /// A drawing that no other name should lie on.
    func body(of figure: Figure, _ marks: [InkMark]) -> CGRect? {
        guard case .stamp = figure.form else { return nil }
        let bounds = marks.map(\.bounds).filter { !$0.isNull }.reduce(CGRect.null) { $0.union($1) }
        return bounds.isNull ? nil : bounds
    }

    func problem(_ figure: Figure) -> String? {
        let brush = brush(of: figure)
        return painters.lazy.compactMap { $0.problem(figure, brush) }.first
    }

    func hidesTrace(_ figure: Figure, during motion: Motion) -> Bool { painters.contains { $0.hidesTrace(figure, during: motion) } }

    /// What color the paper has here, with the washes of the shapes that cover it.
    func ground(at point: CGPoint, under figures: [Figure]) -> InkColor {
        figures.reduce(brush.theme.paper) { color, figure in
            guard figure.form.isClosed, let wash = washed(figure, at: point) else { return color }
            return color.mixed(with: wash, by: wash.alpha)
        }
    }

    private func washed(_ figure: Figure, at point: CGPoint) -> InkColor? {
        guard let ring = Outline.spots(of: figure.form), ring.isClosed else { return nil }
        let brush = brush(of: figure), path = CGMutablePath()
        path.addLines(between: brush.room.points(ring.spots))
        path.closeSubpath()
        return figure.tint != .ink && !figure.isDashed && path.contains(point) ? brush.wash(figure) : nil
    }
}
