/// A stage worked out: every formula read, every name looked up, every step with its time. `frame(at:)` gives the picture at any moment.
///
/// A pure value, made in well under a millisecond on any thread. The same time always gives the same picture, so playing, pausing,
/// scrubbing and filming are all the same thing: asking for frames. At `length`, and in the still picture, everything is where Claude put
/// it, whatever the steps are.
public struct Reel: Equatable, Sendable {
    public let stage: Stage
    public let beats: [Beat]
    /// In seconds. Zero for a stage that does not move.
    public let length: Double
    /// Things and steps that cannot be drawn, and why.
    public let problems: [StageProblem]
    /// The things that look different at some moment of the play. All others can be painted once.
    public let movers: Set<String>

    let actors: [Actor]
    /// Where each thing of the stage is among the actors, in the order they are drawn in.
    private let order: [Int]
    private let slotCount: Int
    private let decimals: [String: Int]

    public init(_ stage: Stage) {
        let built = ReelBuilder(stage)
        self.stage = stage
        (actors, slotCount) = (built.actors, built.slotCount)
        order = stage.things.compactMap { thing in built.actors.firstIndex { $0.thing.id == thing.id } }
        let scene = Scene(actors: built.actors, slotCount: built.slotCount, order: order)
        let (beats, failed) = BeatBuilder(scene: scene, scope: built.scope).beats(for: stage.steps)
        (self.beats, problems) = (beats, built.problems + failed)
        length = beats.map(\.end).max() ?? 0
        movers = Self.movers(beats, built.actors, order)
        decimals = Self.decimals(scene.forms(beats, parts: beats.map { _ in 1 }), built.actors)
    }

    private var scene: Scene { Scene(actors: actors, slotCount: slotCount, order: order) }

    public var still: StageFrame { frame(at: .infinity) }

    public func frame(at time: Double) -> StageFrame {
        let forms = scene.forms(beats, parts: beats.map { $0.part(at: time) })
        let figures = order.compactMap { index -> Figure? in
            let thing = actors[index].thing
            guard let form = forms.shown[index], form.isWhole else { return nil }
            return Figure(
                id: thing.id, form: form, before: forms.before[index], label: thing.label, tint: thing.tint, isDashed: thing.look.isDashed,
                isFaint: thing.look.isFaint, isBelow: thing.look.isBelow, reach: part(of: thing.id, at: time) { $0 == .trace }, presence: part(of: thing.id, at: time) { $0 == .show },
                decimals: decimals(of: thing.id, at: time)
            )
        }
        let running = beats.last { $0.start <= time && time < $0.end }
        return StageFrame(figures: figures, caption: running?.step.caption ?? "")
    }

    /// The still pictures that tell the same story, for Reduce Motion: the start, and the end of every step.
    public var keyTimes: [Double] {
        beats.isEmpty ? [length] : ([0] + beats.map(\.end)).reduce(into: []) { if $0.last != $1 { $0.append($1) } }
    }

    private func part(of id: String, at time: Double, _ isKind: (Beat.Action) -> Bool) -> Double {
        beats.filter { isKind($0.action) && $0.targets.contains(id) }.map { $0.part(at: time) }.min() ?? 1
    }

    // MARK: - Known before it plays

    private static func movers(_ beats: [Beat], _ actors: [Actor], _ order: [Int]) -> Set<String> {
        func targets(_ isKind: (Beat.Action) -> Bool) -> Set<String> {
            beats.filter { isKind($0.action) }.reduce(into: []) { $0.formUnion($1.targets) }
        }
        let entrances = targets { $0 == .trace || $0 == .show }, applied = targets { $0 == .apply }
        var movers = targets { $0 != .trace && $0 != .show && $0 != .apply }
        // Actors come after everything they need, so one pass finds all that follow.
        for actor in actors where !actor.needs.isDisjoint(with: movers) { movers.insert(actor.thing.id) }
        let drawn = order.map { actors[$0] }
        let maps = drawn.indices.filter { drawn[$0].isMatrix && (applied.contains(drawn[$0].thing.id) || movers.contains(drawn[$0].thing.id)) }
        if let first = maps.first, let last = maps.last {
            movers.formUnion(drawn[...last].filter(\.isCarried).map(\.thing.id))
            // Later maps show the grid after the earlier ones, so they move along.
            movers.formUnion(drawn[first...].filter(\.isMatrix).map(\.thing.id))
        }
        return movers.union(entrances)
    }

    private static func decimals(_ still: Scene.Forms, _ actors: [Actor]) -> [String: Int] {
        actors.indices.reduce(into: [:]) { result, index in
            guard case let .number(value)? = still.shown[index] else { return }
            result[actors[index].thing.id] = StageNumber.decimals(for: value)
        }
    }

    /// The still picture writes a number as short as it is. While it runs it has two decimals at least, unless it counts.
    private func decimals(of id: String, at time: Double) -> Int {
        guard let own = decimals[id] else { return 0 }
        let isCounter = actors.first { $0.thing.id == id }?.isCounter ?? false
        return time < length && movers.contains(id) && !isCounter ? max(own, StageNumber.usualDecimals) : own
    }
}

extension Actor {
    var isMatrix: Bool { if case .matrix = recipe { return true } else { return false } }

    /// Whether a linear map takes it along.
    var isCarried: Bool {
        switch recipe {
        case .dot, .curve, .trail, .terms, .arrow, .course, .circle, .angle, .span, .matrix: return true
        case .number, .contour, .field, .area, .bars, .text, .stamp: return false
        }
    }
}

extension StageForm {
    /// False while a formula in it has no value, such as a dot at 1/0, and for what is so far away that numbers cannot tell two places apart.
    var isWhole: Bool {
        switch self {
        case let .grid(map): return [map.a, map.b, map.c, map.d].allSatisfy { StageLimits.range.contains($0) }
        case let .span(along): return along.isNear
        case let .oval(center, first, second): return center.isNear && first.isNear && second.isNear
        case let .stamp(_, spot, size, _): return spot.isNear && size.isFinite && size > 0
        case let .trail(trail): return trail.from.isFinite && trail.to.isFinite
        default: return corners.allSatisfy(\.isNear)
        }
    }
}

private extension Spot {
    var isNear: Bool { StageLimits.range.contains(x) && StageLimits.range.contains(y) }
}
