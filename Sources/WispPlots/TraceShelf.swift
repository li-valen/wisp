import Foundation
import WispVisuals

/// Keeps the last curves that were followed. The ink of a curve, its name and the picture that comes with the next line all ask for the same one, and an
/// equation takes thousands of values.
final class TraceShelf: @unchecked Sendable {
    enum Source: Equatable { case graph(Graph), equation(SpotFormula) }

    private struct Entry { let source: Source, room: StageRoom, curve: TracedCurve }

    static let shared = TraceShelf()
    private static let most = 24
    private let lock = NSLock()
    /// The newest one comes first.
    private var entries: [Entry] = []

    func curve(_ source: Source, in room: StageRoom, _ make: () -> TracedCurve) -> TracedCurve {
        if let known = lock.withLock({ entries.first { $0.source == source && $0.room == room }?.curve }) { return known }
        let curve = make()
        lock.withLock { entries = [Entry(source: source, room: room, curve: curve)] + entries.prefix(Self.most - 1) }
        return curve
    }
}

extension CurveTracer {
    static func known(_ graph: Graph, in room: StageRoom) -> TracedCurve { TraceShelf.shared.curve(.graph(graph), in: room) { traced(graph, in: room) } }
}

extension ContourTracer {
    static func known(_ formula: SpotFormula, in room: StageRoom) -> TracedCurve {
        TraceShelf.shared.curve(.equation(formula), in: room) { ContourTracer(formula, in: room).trace() }
    }
}
