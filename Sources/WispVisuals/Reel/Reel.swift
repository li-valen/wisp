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
    /// Those of them that change their place or their shape, but for what a matrix does to them once.
    let runners: Set<String>
    /// Those that are not the same shape all the way, because a number runs in them or they grow out of something else.
    let changing: Set<String>

    let actors: [Actor]
    /// Where each thing of the stage is among the actors, in the order they are drawn in.
    private let order: [Int]
    private let slotCount: Int
    private let decimals: [String: Int]
    /// The names that are written as math because of what else is on the board.
    private let labels: [String: String]
    /// What has nothing to show in the finished picture, such as a number that has no value. It is never drawn.
    private let blank: Set<String>

    public init(_ stage: Stage) {
        let built = ReelBuilder(stage)
        self.stage = stage
        (actors, slotCount) = (built.actors, built.slotCount)
        order = stage.things.compactMap { thing in built.actors.firstIndex { $0.thing.id == thing.id } }
        let scene = Scene(actors: built.actors, slotCount: built.slotCount, order: order)
        let (beats, failed) = BeatBuilder(scene: scene, scope: built.scope, view: stage.view).beats(for: stage.steps)
        let still = scene.forms(beats, parts: beats.map { _ in 1 })
        let flaws = Self.flaws(scene, beats, still, stage)
        (self.beats, problems, blank) = (beats, built.problems + failed + flaws.problems, flaws.blank)
        length = beats.map(\.end).max() ?? 0
        (movers, runners) = Self.movers(beats, built.actors, order)
        changing = Self.followers(of: Self.targets(beats) { action in
            switch action {
            case .run, .morph: return true
            case .trace, .show, .apply, .move: return false
            }
        }, built.actors)
        decimals = Self.decimals(still, built.actors, stage)
        let ids = Set(stage.things.map(\.id))
        labels = Dictionary(uniqueKeysWithValues: stage.things.map { ($0.id, StageLabel.text($0.label, among: ids)) })
    }

    private var scene: Scene { Scene(actors: actors, slotCount: slotCount, order: order) }

    public var still: StageFrame { frame(at: .infinity) }

    public func frame(at time: Double) -> StageFrame {
        let forms = scene.forms(beats, parts: beats.map { $0.part(at: time) })
        let figures = order.compactMap { index -> Figure? in
            let thing = actors[index].thing
            guard !blank.contains(thing.id), let form = forms.shown[index], form.isWhole else { return nil }
            return Figure(
                id: thing.id, form: form, before: forms.before[index], label: labels[thing.id] ?? thing.label, tint: thing.tint, isDashed: thing.look.isDashed,
                isFaint: thing.look.isFaint, isBelow: thing.look.isBelow, reach: part(of: thing.id, at: time) { $0 == .trace }, presence: part(of: thing.id, at: time) { $0 == .show },
                arrival: forms.before[index] == nil ? 1 : arrival(of: index, at: time), decimals: decimals(of: thing.id, at: time)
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

    /// How much of the matrices after a thing is done.
    private func arrival(of index: Int, at time: Double) -> Double {
        let later = Set(order.drop { $0 != index }.map { actors[$0].thing.id })
        return beats.filter { $0.action == .apply && !$0.targets.isDisjoint(with: later) }.map { $0.part(at: time) }.min() ?? 1
    }

    // MARK: - Known before it plays

    private static func targets(_ beats: [Beat], _ isKind: (Beat.Action) -> Bool) -> Set<String> {
        beats.filter { isKind($0.action) }.reduce(into: []) { $0.formUnion($1.targets) }
    }

    /// These things and all that is made from them. Actors come after everything they need, so one pass finds all of it.
    private static func followers(of ids: Set<String>, _ actors: [Actor]) -> Set<String> {
        actors.reduce(into: ids) { found, actor in if !actor.needs.isDisjoint(with: found) { found.insert(actor.thing.id) } }
    }

    private static func movers(_ beats: [Beat], _ actors: [Actor], _ order: [Int]) -> (all: Set<String>, runners: Set<String>) {
        let entrances = targets(beats) { $0 == .trace || $0 == .show }, applied = targets(beats) { $0 == .apply }
        var movers = followers(of: targets(beats) { $0 != .trace && $0 != .show && $0 != .apply }, actors)
        let drawn = order.map { actors[$0] }
        // A matrix whose numbers run takes along what it carries.
        let running = drawn.lastIndex { $0.isMatrix && movers.contains($0.thing.id) }.map { drawn[...$0].filter(\.isCarried).map(\.thing.id) } ?? []
        let runners = movers.union(running)
        let maps = drawn.indices.filter { drawn[$0].isMatrix && (applied.contains(drawn[$0].thing.id) || movers.contains(drawn[$0].thing.id)) }
        if let first = maps.first, let last = maps.last {
            movers.formUnion(drawn[...last].filter(\.isCarried).map(\.thing.id))
            // Later maps show the grid after the earlier ones, so they move along.
            movers.formUnion(drawn[first...].filter(\.isMatrix).map(\.thing.id))
        }
        return (movers.union(entrances), runners)
    }

    /// What the matrices are called that carry a thing, the first one first. Nil for one whose name is a word.
    func maps(after id: String) -> [String?] {
        order.map { actors[$0] }.drop { $0.thing.id != id }.dropFirst().filter(\.isMatrix).map { actor in
            let label = StageLabel.math(actor.thing.label).flatMap { $0.contains("=") ? nil : $0 }
            return label ?? StageLabel.math(actor.thing.id)
        }
    }

    /// Numbers of one round that cannot be written in full have as many decimals as those next to them, so that they can be compared.
    private static func decimals(_ still: Scene.Forms, _ actors: [Actor], _ stage: Stage) -> [String: Int] {
        let numbers = actors.indices.compactMap { index -> (id: String, value: Double, own: Int)? in
            guard case let .number(value)? = still.shown[index] else { return nil }
            return (actors[index].thing.id, value, StageNumber.decimals(for: value))
        }
        return numbers.reduce(into: [:]) { result, number in
            let others = numbers.filter { StageNumber.isExact($0.value, decimals: $0.own) && stage.round(of: $0.id) == stage.round(of: number.id) }.map(\.own)
            result[number.id] = StageNumber.isExact(number.value, decimals: number.own) ? number.own : max(number.own, others.max() ?? 0)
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
