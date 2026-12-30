import Foundation

/// Finds a view for a stage that came without one, so that nothing leaves the paper at any moment of the play.
extension Reel {
    private enum Fit {
        static let air = 0.08
        static let samples = 120
        /// Curves that shoot up, such as 1/x, do not decide alone how much is shown.
        static let share = 0.06
        static let plot = StageView(x: -5 ... 5, y: -3 ... 3)
        static let grid = StageView(x: -4 ... 4, y: -3 ... 3)
        /// Things that are no further out than this are seen together with the origin.
        static let near = 10.0
        /// Relative to its numbers, a range smaller than this is one number.
        static let nothing = 1e-9
        /// The paper for a sketch, in points, and how high the largest drawing on it may get. A single one would fill all of it otherwise.
        static let paper = (width: 584.0, height: 363.0), drawing = 150.0
        /// Below a drawing, for its name.
        static let name = 0.35
    }

    public func fittingView() -> StageView {
        let usual = stage.kind == .plot ? Fit.plot : Fit.grid
        let moments = beats.flatMap { [$0.start, ($0.start + $0.end) / 2, $0.end] } + [length]
        let forms = moments.flatMap { time in frame(at: time).figures.flatMap { [$0.form] + ($0.before.map { [$0] } ?? []) } }
        let (graphs, corners) = (forms.flatMap(Self.graphs), forms.flatMap(Self.corners))
        let ends = corners.map(\.x) + graphs.flatMap { [$0.from, $0.to].compactMap { $0 } }
        let x: ClosedRange<Double>
        if let across = stage.across { x = across } else {
            guard let range = Self.range(ends) ?? (graphs.isEmpty ? nil : usual.x) else { return usual }
            x = Self.aired(surrounded(range, usual.x, isEndless: graphs.contains { $0.from == nil }))
        }
        let heights = Self.range(corners.map(\.y) + graphs.flatMap { Self.heights($0, x) }) ?? usual.y
        let y = Self.aired(isWaiting ? surrounded(heights, usual.y, isEndless: false) : heights)
        // Vectors start at the origin, so it has to be there.
        switch stage.kind {
        case .grid: return StageView(x: Self.around(x, 0), y: Self.around(y, 0))
        case .plot: return StageView(x: x, y: y)
        case .sketch: return composed(x, y, forms)
        }
    }

    /// Everything in the middle of the paper, as large as it gets while the drawings on it still look like drawings.
    private func composed(_ x: ClosedRange<Double>, _ y: ClosedRange<Double>, _ forms: [StageForm]) -> StageView {
        let sizes = forms.compactMap { form -> Double? in
            if case let .stamp(name, _, size, _) = form, WrittenWord(name) == nil { return size } else { return nil }
        }
        let scale = min(Fit.paper.width / (x.upperBound - x.lowerBound), Fit.paper.height / (y.upperBound - y.lowerBound))
        let wider = max(1, (sizes.max() ?? 0) * scale / Fit.drawing)
        func grown(_ range: ClosedRange<Double>) -> ClosedRange<Double> {
            let (middle, half) = ((range.lowerBound + range.upperBound) / 2, (range.upperBound - range.lowerBound) / 2 * wider)
            return middle - half ... middle + half
        }
        return StageView(x: grown(x), y: grown(y))
    }

    /// It is going to move, but nobody knows how yet: steps come after the words that settle the view.
    private var isWaiting: Bool { stage.mark != .still && beats.isEmpty && stage.kind != .sketch }

    /// More than the points alone, where there is more to see: a curve without ends is seen on both sides of the origin, and what is about to move
    /// can come from anywhere on the usual paper.
    private func surrounded(_ range: ClosedRange<Double>, _ usual: ClosedRange<Double>, isEndless: Bool) -> ClosedRange<Double> {
        let far = max(abs(range.lowerBound), abs(range.upperBound)), size = range.upperBound - range.lowerBound
        guard isWaiting || isEndless && stage.kind == .plot else { return range }
        if far > Fit.near { return range.lowerBound - size / 2 ... range.upperBound + size / 2 }
        let least = isWaiting ? usual : -far - 1 ... far + 1
        return min(range.lowerBound, least.lowerBound) ... max(range.upperBound, least.upperBound)
    }

    private static func corners(_ form: StageForm) -> [Spot] {
        switch form {
        case let .trail(trail): return trail.spots(at: (0 ... Fit.samples).map { trail.from + (trail.to - trail.from) * Double($0) / Double(Fit.samples) }).filter(\.isFinite)
        case let .stamp(_, spot, size, _): return [spot - Spot(size, size * (1 + Fit.name)) / 2, spot + Spot(size, size) / 2]
        case let .path(spots): return Outline.smooth(spots, isClosed: false)
        case let .blob(spots): return Outline.smooth(spots, isClosed: true)
        case let .area(graph, _): return [Spot(graph.from ?? 0, 0)]
        case let .graph(graph) where graph.placement != .still: return moved(graph)
        default: return form.corners
        }
    }

    /// Where a matrix has taken a curve with ends, without the pieces that run away. One without ends is seen in part, wherever it is.
    private static func moved(_ graph: Graph) -> [Spot] {
        guard let from = graph.from, let to = graph.to, from.isFinite, to.isFinite else { return [] }
        let kept = heights(graph, min(from, to) ... max(from, to)), places = (0 ... Fit.samples).map { from + (to - from) * Double($0) / Double(Fit.samples) }
        guard let low = kept.min(), let high = kept.max() else { return [] }
        return zip(places, graph.heights(at: places)).filter { low <= $1 && $1 <= high }.map { graph.placement(Spot($0, $1)) }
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
        let room = max(last - first, Fit.nothing * abs(last)) * 0.6
        return [max(low, first - room), min(high, last + room)]
    }

    private static func range(_ values: [Double]) -> ClosedRange<Double>? {
        guard let low = values.min(), let high = values.max() else { return nil }
        let limits = StageLimits.range
        func inside(_ value: Double) -> Double { min(max(value, limits.lowerBound), limits.upperBound) }
        return inside(low) ... inside(high)
    }

    private static func aired(_ range: ClosedRange<Double>) -> ClosedRange<Double> {
        let size = range.upperBound - range.lowerBound, far = max(abs(range.lowerBound), abs(range.upperBound))
        let air = size > Fit.nothing * far ? size * Fit.air : max(1, far / 10)
        return range.lowerBound - air ... range.upperBound + air
    }

    private static func around(_ range: ClosedRange<Double>, _ value: Double) -> ClosedRange<Double> {
        min(range.lowerBound, value - 0.5) ... max(range.upperBound, value + 0.5)
    }
}
