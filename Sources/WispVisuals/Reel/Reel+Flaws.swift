/// Finds what can be read and still has nothing to show, so that no picture quietly lacks something or shows part of a sum.
extension Reel {
    private static let samples = 48
    /// Where a curve is asked for a value when it has no ends and the board has no view yet.
    private static let usual = -5.0 ... 5.0

    static func flaws(_ scene: Scene, _ beats: [Beat], _ still: Scene.Forms, _ stage: Stage) -> (problems: [StageProblem], blank: Set<String>) {
        let view = stage.view?.x ?? stage.across ?? usual
        func reason(_ index: Int, _ forms: Scene.Forms) -> String? {
            forms.shown[index].flatMap { flaw(of: scene.actors[index], $0, forms.slots, view) }
        }
        let blank = scene.actors.indices.compactMap { index in reason(index, still).map { StageProblem(id: scene.actors[index].thing.id, reason: $0) } }
        let ids = Set(blank.map(\.id))
        // What a number runs through can be too much, too, and then there is nothing to see until it is not.
        let moments = beats.indices.map { place in scene.forms(beats, parts: beats.indices.map { $0 < place ? 1 : 0 }) }
        let running = scene.actors.indices.compactMap { index -> StageProblem? in
            let id = scene.actors[index].thing.id
            guard !ids.contains(id), let reason = moments.lazy.compactMap({ forms in forms.shown[index].flatMap { tooMuch(scene.actors[index], $0, forms.slots, view) } }).first else { return nil }
            return StageProblem(id: id, reason: reason + " while it runs")
        }
        return (blank + running, ids)
    }

    /// Why there is nothing to see of it. Nil for what is fine.
    private static func flaw(of actor: Actor, _ form: StageForm, _ slots: [Double], _ view: ClosedRange<Double>) -> String? {
        if let reason = tooMuch(actor, form, slots, view) { return reason }
        switch form {
        case let .number(value): return value.isFinite ? nil : "it has no value"
        case let .graph(graph) where graph.start.isEmpty: return graph.heights(at: places(graph, view)).contains(where: \.isFinite) ? nil : "it has no value in sight"
        case .graph, .grid, .contour, .field, .area, .bars: return nil
        default: return form.isWhole ? nil : "it has no place, or one that is much too far away"
        }
    }

    private static func tooMuch(_ actor: Actor, _ form: StageForm, _ slots: [Double], _ view: ClosedRange<Double>) -> String? {
        let words = "a sum in it is too long. A number adds up to \(Program.mostTerms) terms, and a curve about as many steps as 500 short ones have"
        switch (actor.recipe, form) {
        case let (.number(program), .number(value)) where !value.isFinite: return program.isTooLong(slots: slots) ? words : nil
        case let (.bars(_, _, count, _), _):
            return count.value(slots: slots) < Double(Recipe.mostBars) + 1 ? nil : "there can be \(Recipe.mostBars) bars at most"
        case let (.curve(program, _), .graph(graph)), let (.terms(program, nil, _), .graph(graph)):
            return places(graph, view).contains { program.isTooLong(at: $0, slots: slots) } ? words : nil
        case let (.contour(program), _), let (.field(program, _), _): return program.isTooLong(at: 0.5, 0.5, slots: slots) ? words : nil
        default: return nil
        }
    }

    /// Some of the places that a curve is about, whole numbers among them. The last one of a row of dots has the longest sum.
    private static func places(_ graph: Graph, _ view: ClosedRange<Double>) -> [Double] {
        let (from, to) = (graph.from ?? view.lowerBound, graph.to ?? view.upperBound)
        guard from.isFinite, to.isFinite else { return [] }
        if graph.isCounted { return Array(stride(from: from.rounded(.up), through: to.rounded(.down), by: max(1, ((to - from) / Double(samples)).rounded(.up)))) + [to.rounded(.down)] }
        return (0 ... samples).map { from + (to - from) * Double($0) / Double(samples) }
    }
}
