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
    private let hasEpsilon: Bool
    private var state: [String: Progress] = [:]

    private enum Progress { case started, done }

    init(_ stage: Stage) {
        self.stage = stage
        hasEpsilon = Self.hasEpsilon(stage)
        stage.things.forEach { make($0) }
    }

    /// Makes what a thing needs, and then the thing. Something that cannot be made means nothing to others, so they say so too.
    private mutating func make(_ thing: Thing) {
        guard state[thing.id] == nil else { return }
        state[thing.id] = .started
        defer { state[thing.id] = .done }
        let needs = needs(of: thing)
        for id in needs.sorted() {
            if state[id] == .started { return fail(thing.id, FormulaError.circular(id)) }
            if let other = stage.things.first(where: { $0.id == id }) { make(other) }
        }
        do {
            let recipe = try Recipe(thing, in: scope)
            let actor = Actor(thing: thing, recipe: recipe, slot: slotCount, needs: needs, isCounter: StageNumber.isCounter(thing, stage.steps))
            if thing.id != FormulaWords.epsilon || hasEpsilon { scope.meanings[thing.id] = recipe.meaning(of: thing, slot: slotCount, in: scope) }
            slotCount += recipe.slotCount
            actors.append(actor)
        } catch {
            fail(thing.id, error)
        }
    }

    private mutating func fail(_ id: String, _ error: Error) {
        problems.append(StageProblem(id: id, reason: error.localizedDescription))
    }

    /// Whether `e` was put on the board before a formula used it as Euler's number. What stands in a picture never changes its meaning.
    private static func hasEpsilon(_ stage: Stage) -> Bool {
        let first = stage.things.first { $0.id == FormulaWords.epsilon || $0.shape.names.contains(FormulaWords.epsilon) }
        return first.map { $0.id == FormulaWords.epsilon && !$0.shape.names.contains(FormulaWords.epsilon) } ?? false
    }

    private func needs(of thing: Thing) -> Set<String> {
        let sources = stage.steps.compactMap { step -> String? in
            guard case let .morph(id, from) = step.motion, id == thing.id else { return nil }
            return from
        }
        let builtIn: Set<String> = hasEpsilon ? [] : [FormulaWords.epsilon]
        return thing.shape.names.subtracting(builtIn).union(sources).intersection(stage.things.map(\.id))
    }
}
