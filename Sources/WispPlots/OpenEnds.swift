import WispVisuals

/// Where one piece of a curve ends and the next one begins at another height, a dot says which of them has the point. The other end is open then, and
/// gets a ring.
struct OpenEnds: Sendable {
    private enum Side { case from, to }

    private var open: [String: [Side]] = [:]

    init() {}

    init(_ reel: Reel) {
        let figures = reel.still.figures
        let dots = figures.compactMap { figure -> Spot? in if case let .dot(spot) = figure.form, !figure.isFaint, !figure.isDashed { return spot } else { return nil } }
        let pieces = figures.compactMap { figure -> (id: String, graph: Graph)? in
            if case let .graph(graph) = figure.form, !graph.isCounted, graph.placement == .still { return (figure.id, graph) } else { return nil }
        }
        for left in pieces {
            for right in pieces where left.id != right.id {
                guard let end = left.graph.to, let start = right.graph.from, abs(end - start) < 1e-9 * max(1, abs(end)) else { continue }
                let (first, second) = (left.graph.height(at: end), right.graph.height(at: start)), least = 1e-6 * max(1, abs(first), abs(second))
                guard abs(first - second) > least else { continue }
                func isFilled(_ height: Double) -> Bool { dots.contains { abs($0.x - end) < 1e-9 * max(1, abs(end)) && abs($0.y - height) < least } }
                if isFilled(second), !isFilled(first) { open[left.id, default: []].append(.to) }
                if isFilled(first), !isFilled(second) { open[right.id, default: []].append(.from) }
            }
        }
    }

    func of(_ id: String, _ graph: Graph) -> [Spot] {
        (open[id] ?? []).compactMap { side in (side == .from ? graph.from : graph.to).map { Spot($0, graph.height(at: $0)) } }.filter(\.isFinite)
    }
}
