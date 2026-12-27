import Foundation

/// Finds a view for a stage that came without one, so that nothing leaves the paper at any moment of the play.
extension Reel {
    private enum Fit {
        static let air = 0.08
        static let samples = 120
        /// Curves that shoot up, such as 1/x, do not decide alone how much is shown.
        static let share = 0.06
        static let plot = StageView(x: -5 ... 5, y: -3 ... 3)
        static let plane = StageView(x: -4 ... 4, y: -3 ... 3)
    }

    public func fittingView() -> StageView {
        let usual = stage.kind == .plot ? Fit.plot : Fit.plane
        let moments = beats.flatMap { [$0.start, ($0.start + $0.end) / 2, $0.end] } + [length]
        let forms = moments.flatMap { time in frame(at: time).figures.flatMap { [$0.form] + ($0.before.map { [$0] } ?? []) } }
        let corners = forms.flatMap(Self.corners)
        let ends = forms.flatMap(Self.graphs).flatMap { [$0.from, $0.to].compactMap { $0 } }
        guard let across = Self.range(corners.map(\.x) + ends) ?? (forms.flatMap(Self.graphs).isEmpty ? nil : usual.x) else { return usual }
        let x = Self.aired(across, usual.x)
        let heights = forms.flatMap(Self.graphs).flatMap { Self.heights($0, x) }
        let y = Self.aired(Self.range(corners.map(\.y) + heights) ?? usual.y, usual.y)
        // The plane without its origin would be hard to read.
        return stage.kind == .plane ? StageView(x: Self.around(x, 0), y: Self.around(y, 0)) : StageView(x: x, y: y)
    }

    private static func corners(_ form: StageForm) -> [Spot] {
        switch form {
        case let .trail(trail): return trail.spots(at: (0 ... Fit.samples).map { trail.from + (trail.to - trail.from) * Double($0) / Double(Fit.samples) }).filter(\.isFinite)
        case let .stamp(_, spot, size, _): return [spot - Spot(size, size) / 2, spot + Spot(size, size) / 2]
        case let .path(spots): return Outline.smooth(spots, isClosed: false)
        case let .blob(spots): return Outline.smooth(spots, isClosed: true)
        case let .area(graph, _): return [Spot(graph.from ?? 0, 0)]
        default: return form.corners
        }
    }

    private static func graphs(_ form: StageForm) -> [Graph] {
        switch form {
        case let .graph(graph): return [graph]
        case let .area(top, bottom): return [top] + (bottom.map { [$0] } ?? [])
        default: return []
        }
    }

    /// The heights that say what a curve looks like, without the few that run away.
    private static func heights(_ graph: Graph, _ x: ClosedRange<Double>) -> [Double] {
        let (from, to) = (graph.from ?? x.lowerBound, graph.to ?? x.upperBound)
        let heights = graph.heights(at: (0 ... Fit.samples).map { from + (to - from) * Double($0) / Double(Fit.samples) }).filter(\.isFinite).sorted()
        guard let low = heights.first, let high = heights.last else { return [] }
        let cut = Int(Double(heights.count) * Fit.share)
        let (first, last) = (heights[cut], heights[heights.count - 1 - cut])
        let room = max(last - first, 1e-9) * 0.6
        return [max(low, first - room), min(high, last + room)]
    }

    private static func range(_ values: [Double]) -> ClosedRange<Double>? {
        guard let low = values.min(), let high = values.max() else { return nil }
        return max(low, StageLimits.range.lowerBound) ... min(max(high, low), StageLimits.range.upperBound)
    }

    private static func aired(_ range: ClosedRange<Double>, _ usual: ClosedRange<Double>) -> ClosedRange<Double> {
        let size = range.upperBound - range.lowerBound
        guard size > 1e-9 else { return range.lowerBound - 1 ... range.upperBound + 1 }
        return range.lowerBound - size * Fit.air ... range.upperBound + size * Fit.air
    }

    private static func around(_ range: ClosedRange<Double>, _ value: Double) -> ClosedRange<Double> {
        min(range.lowerBound, value - 0.5) ... max(range.upperBound, value + 0.5)
    }
}
