/// A thing with its recipe and the slots that others read it from.
struct Actor: Equatable, Sendable {
    let thing: Thing
    let recipe: Recipe
    let slot: Int
    /// The things it is made from.
    let needs: Set<String>
    /// A number that stays whole while it runs.
    let isCounter: Bool
}

/// Makes the actors of a reel: looks up every name once, in an order in which everything is known before it is used.
struct ReelBuilder {
    private(set) var actors: [Actor] = []
    private(set) var problems: [StageProblem] = []
    private(set) var slotCount = 0
    private(set) var scope = FormulaScope()

    private let stage: Stage
    /// What cannot be read because nobody knows which `e` it means.
    private let unclear: Set<String>
    private var state: [String: Progress] = [:]

    private enum Progress { case started, done }

    init(_ stage: Stage) {
        self.stage = stage
        unclear = Self.unclear(stage)
        stage.things.forEach { make($0) }
    }

    /// Makes what a thing needs, and then the thing. Something that cannot be made means nothing to others, so they say so too.
    private mutating func make(_ thing: Thing) {
        guard state[thing.id] == nil else { return }
        state[thing.id] = .started
        defer { state[thing.id] = .done }
        guard !unclear.contains(thing.id) else { return fail(thing.id, FormulaError.unclearEpsilon) }
        let needs = needs(of: thing)
        for id in needs.sorted() {
            if state[id] == .started { return fail(thing.id, FormulaError.circular(id)) }
            if let other = stage.things.first(where: { $0.id == id }) { make(other) }
        }
        do {
            let recipe = try Recipe(thing, in: scope)
            let actor = Actor(thing: thing, recipe: recipe, slot: slotCount, needs: needs, isCounter: StageNumber.isCounter(thing, stage.steps))
            scope.meanings[thing.id] = recipe.meaning(of: thing, slot: slotCount, in: scope)
            slotCount += recipe.slotCount
            actors.append(actor)
        } catch {
            fail(thing.id, error)
        }
    }

    private mutating func fail(_ id: String, _ error: Error) {
        problems.append(StageProblem(id: id, reason: error.localizedDescription))
    }

    /// Something called `e` is that thing in every formula, but for powers such as `e^x`. When a line before it has used `e` as Euler's number, that line
    /// stays as it is. Then the thing is left out, and so is whatever comes after it and says `e`, or the paper would show ε = 0.5 next to 2.72.
    private static func unclear(_ stage: Stage) -> Set<String> {
        guard let place = stage.things.firstIndex(where: { $0.id == FormulaWords.epsilon && $0.shape.isValue }) else { return [] }
        func says(_ thing: Thing) -> Bool { thing.shape.names.contains(FormulaWords.epsilon) }
        guard stage.things[...place].contains(where: says) else { return [] }
        return Set(stage.things[place...].filter { $0.id == FormulaWords.epsilon || says($0) }.map(\.id))
    }

    private func needs(of thing: Thing) -> Set<String> {
        let sources = stage.steps.compactMap { step -> String? in
            guard case let .morph(id, from) = step.motion, id == thing.id else { return nil }
            return from
        }
        // A line that has used Euler's number needs nothing that is called like it.
        let builtIn: Set<String> = unclear.isEmpty ? [] : [FormulaWords.epsilon]
        return thing.shape.names.subtracting(builtIn).union(sources).intersection(stage.things.map(\.id))
    }
}

private extension ThingShape {
    /// Whether other formulas can read a number, a place or a matrix from it. Curves and equations have only their name in common with those.
    var isValue: Bool {
        switch self {
        case let .formula(formula, span): return span == nil && formula.names.isDisjoint(with: FormulaWords.variables)
        case let .pair(across, up, span): return span == nil && across.names.union(up.names).isDisjoint(with: FormulaWords.variables)
        case .equation, .area, .bars: return false
        case .arrow, .line, .path, .polygon, .blob, .circle, .angle, .text, .matrix, .span, .stamp: return true
        }
    }
}
