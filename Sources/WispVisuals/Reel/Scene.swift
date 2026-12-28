/// Works out where everything is, given how much of each step is done.
struct Scene {
    struct Forms {
        /// As the picture shows them.
        var shown: [StageForm?]
        /// Before the linear maps on the board, for what they carried.
        var before: [StageForm?]
        /// What other formulas read.
        var slots: [Double]
    }

    let actors: [Actor]
    let slotCount: Int
    /// The actors in the order of the stage.
    let order: [Int]

    /// `parts` has one number from 0 to 1 for each beat.
    func forms(_ beats: [Beat], parts: [Double]) -> Forms {
        var forms = Forms(shown: Array(repeating: nil, count: actors.count), before: Array(repeating: nil, count: actors.count), slots: Array(repeating: 0, count: slotCount))
        for (index, actor) in actors.enumerated() {
            let form = moved(actor.recipe.form(forms.slots), actor, beats, parts, forms)
            write(form, actor, into: &forms.slots)
            forms.shown[index] = form
        }
        carry(&forms, beats, parts)
        return forms
    }

    /// Takes the steps back that are not done yet, the last one first.
    private func moved(_ form: StageForm, _ actor: Actor, _ beats: [Beat], _ parts: [Double], _ forms: Forms) -> StageForm {
        var form = form
        for (beat, part) in zip(beats, parts).reversed() where part < 1 && beat.targets.contains(actor.thing.id) {
            switch (beat.action, form) {
            case let (.run(from), .number(value)): form = .number(from + (value - from) * part)
            case let (.move(move), _): form = form.placed(by: move.placement(part)) ?? form
            case let (.morph(source, match), _): form = morphed(form, from: source, by: part, match, forms)
            default: break
            }
        }
        guard case let .number(value) = form, actor.isCounter else { return form }
        return .number(value.rounded())
    }

    private func morphed(_ form: StageForm, from source: String, by part: Double, _ match: Outline.Match, _ forms: Forms) -> StageForm {
        guard let index = actors.firstIndex(where: { $0.thing.id == source }), let start = forms.shown[index] else { return form }
        if case let (.graph(first), .graph(last)) = (start, form) { return .graph(last.grown(from: first, by: part)) }
        return Outline.mixed(from: start, to: form, by: part, match) ?? form
    }

    private func write(_ form: StageForm, _ actor: Actor, into slots: inout [Double]) {
        switch form {
        case let .number(value): slots[actor.slot] = value
        case let .grid(map): (slots[actor.slot], slots[actor.slot + 1], slots[actor.slot + 2], slots[actor.slot + 3]) = (map.a, map.b, map.c, map.d)
        default:
            guard actor.recipe.slotCount == 2 else { return }
            let place = form.place ?? Spot(.nan, .nan)
            (slots[actor.slot], slots[actor.slot + 1]) = (place.x, place.y)
        }
    }

    /// A matrix moves everything that was put on the board before it, and the grids of earlier ones. Formulas still see the places
    /// from before, since `T(u)` is about the vector u and not about where T has taken it.
    private func carry(_ forms: inout Forms, _ beats: [Beat], _ parts: [Double]) {
        var later = LinearMap.identity
        var hasMap = false
        for index in order.reversed() {
            let actor = actors[index]
            if case let .grid(map)? = forms.shown[index] {
                let part = zip(beats, parts).first { $0.0.action == .apply && $0.0.targets.contains(actor.thing.id) && $0.1 < 1 }?.1 ?? 1
                later = later.after(map.part(part))
                hasMap = true
            } else if hasMap, actor.isCarried, let form = forms.shown[index] {
                forms.before[index] = form
                forms.shown[index] = form.placed(by: Placement(map: later))
            }
        }
        showGrid(later, &forms)
    }

    /// There is one moved grid, however many matrices move it. The last of them shows it.
    private func showGrid(_ map: LinearMap, _ forms: inout Forms) {
        let matrices = order.filter { if case .grid? = forms.shown[$0] { return true } else { return false } }
        matrices.dropLast().forEach { forms.shown[$0] = nil }
        matrices.last.map { forms.shown[$0] = .grid(map) }
    }
}

/// Gives every step its time, and finds what it needs to know about the finished picture.
struct BeatBuilder {
    let scene: Scene
    let scope: FormulaScope
    /// What the paper shows, once that is known.
    let view: StageView?

    /// From the last step to the first: each one ends where the next one starts.
    func beats(for steps: [Step]) -> ([Beat], [StageProblem]) {
        let (known, unknown) = sorted(steps)
        let times = BeatTimes(known.map(\.step)).spans
        var problems = unknown
        var beats = zip(known, times).map { item, time in
            Beat(step: item.step, index: item.index, start: time.start, seconds: time.seconds, targets: Set(item.step.motion.targets), action: .show)
        }
        for place in beats.indices.reversed() {
            // Steps before this one are done by its end, whatever they are, and those after it have not begun.
            let after = scene.forms(beats, parts: beats.indices.map { $0 <= place ? 1 : 0 })
            do {
                let beat = beats[place]
                beats[place] = Beat(
                    step: beat.step, index: beat.index, start: beat.start, seconds: beat.seconds, targets: beat.targets,
                    action: try action(for: beat.step.motion, after)
                )
            } catch {
                problems.append(StageProblem(id: StageText.line(beats[place].step), reason: error.localizedDescription))
                beats[place] = Beat(step: beats[place].step, index: beats[place].index, start: 0, seconds: 0, targets: [], action: .show)
            }
        }
        return (beats.filter { !$0.targets.isEmpty }, problems)
    }

    private func sorted(_ steps: [Step]) -> (known: [(step: Step, index: Int)], unknown: [StageProblem]) {
        let ids = Set(scene.actors.map(\.thing.id))
        return steps.enumerated().reduce(into: (known: [], unknown: [])) { result, item in
            if let missing = item.element.motion.targets.first(where: { !ids.contains($0) }) {
                result.unknown.append(StageProblem(id: StageText.line(item.element), reason: FormulaError.unknownName(missing).localizedDescription))
            } else {
                result.known.append((item.element, item.offset))
            }
        }
    }

    private func action(for motion: Motion, _ after: Scene.Forms) throws -> Beat.Action {
        switch motion {
        case .trace: return .trace
        case .show: return .show
        case let .run(id, from):
            guard case .number? = form(id, after) else { throw StageLineError("\(id) is not a number") }
            return .run(from: try finite(FormulaCompiler.number(from.node, in: scope).value(slots: after.slots)))
        case let .apply(id):
            // A picture in one word, such as `space:[…]`, shows by itself what its matrix does.
            if written(id) != nil { return .trace }
            guard scene.actors.contains(where: { $0.thing.id == id && $0.isMatrix }) else { throw StageLineError("\(id) is not a matrix") }
            return .apply
        case let .slide(id, from):
            guard let form = form(id, after), form.placed(by: .still) != nil else { throw StageLineError("\(id) cannot be moved") }
            return .move(.shift(try way(from, to: form, after)))
        case let .turn(ids, _, _) where isShownByItself(ids), let .flip(ids, _, _) where isShownByItself(ids): return .trace
        case let .turn(ids, degrees, about):
            let forms = try movable(ids, after)
            let angle = try finite(FormulaCompiler.number(degrees.node, in: scope).value(slots: after.slots)) * .pi / 180
            return .move(.turn(angle, about: try about.map { try spot($0, after) } ?? Self.middle(of: forms)))
        case let .flip(ids, first, second):
            _ = try movable(ids, after)
            let (from, to) = (try spot(first, after), try spot(second, after))
            guard from.distance(to: to) > 1e-9 else { throw StageLineError("the line needs two different places") }
            return .move(.flip(from, along: (to - from) / from.distance(to: to)))
        case let .morph(id, source): return .morph(from: source, try match(id, source, after))
        }
    }

    /// How far something has come. A curve has no place of its own, so `-4,0` means from that far away. Nobody knows where the middle of a shape with
    /// corners is either: Claude means from that far away as well, or where its first corner was. The first one counts if the shape is on the paper then.
    /// The name of a thing is always a place.
    private func way(_ from: Place, to form: StageForm, _ after: Scene.Forms) throws -> Spot {
        let start = try spot(from, after)
        switch form {
        case .polygon, .blob, .line, .path, .outline:
            guard from.isWritten, let corner = form.corners.first else { return start - (form.place ?? .origin) }
            func isSeen(_ way: Spot) -> Bool { form.corners.allSatisfy { shows($0 + way) } }
            let isFarAway = start.distance(to: .origin) > 1e-9 && (isSeen(start) || !isSeen(start - corner))
            return isFarAway ? start : start - corner
        default: return start - (form.place ?? .origin)
        }
    }

    /// Whether this is in the picture, or right beside it.
    private func shows(_ spot: Spot) -> Bool {
        guard let view else { return true }
        func has(_ range: ClosedRange<Double>, _ value: Double) -> Bool {
            let air = (range.upperBound - range.lowerBound) * 0.1
            return (range.lowerBound - air ... range.upperBound + air).contains(value)
        }
        return has(view.x, spot.x) && has(view.y, spot.y)
    }

    /// What a stamp is that says all of it in its name.
    private func written(_ id: String) -> WrittenWord? {
        guard case let .stamp(name, _, _)? = scene.actors.first(where: { $0.thing.id == id })?.thing.shape else { return nil }
        return WrittenWord(name)
    }

    /// Groups and permutations have movements of their own, and nothing else about them can turn.
    private func isShownByItself(_ ids: [String]) -> Bool { ids.allSatisfy { written($0).map { $0 != .space } ?? false } }

    private func match(_ id: String, _ source: String, _ after: Scene.Forms) throws -> Outline.Match {
        guard let start = form(source, after), let end = form(id, after) else { throw FormulaError.unknownName(source) }
        if case (.graph, .graph) = (start, end) { return Outline.Match() }
        guard let match = Outline.match(from: start, to: end) else { throw StageLineError("\(source) cannot turn into \(id)") }
        return match
    }

    private func form(_ id: String, _ forms: Scene.Forms) -> StageForm? {
        scene.actors.firstIndex { $0.thing.id == id }.flatMap { forms.before[$0] ?? forms.shown[$0] }
    }

    private func movable(_ ids: [String], _ after: Scene.Forms) throws -> [StageForm] {
        try ids.map { id in
            guard let form = form(id, after), form.placed(by: .still) != nil else { throw StageLineError("\(id) cannot be moved") }
            if let word = written(id), word != .space { throw StageLineError("\(id) shows its own movement, on its own: trace \(id)") }
            return form
        }
    }

    private func spot(_ place: Place, _ after: Scene.Forms) throws -> Spot {
        let spot = try PlaceProgram(place, in: scope).spot(after.slots)
        guard spot.isFinite else { throw StageLineError("\(place.source) has no value") }
        return spot
    }

    private func finite(_ value: Double) throws -> Double {
        guard value.isFinite else { throw StageLineError("a number has no value") }
        return value
    }

    /// Arrows from one spot turn around it. A shape turns around its own middle and takes the rest along. Otherwise it is the middle of
    /// everything.
    private static func middle(of forms: [StageForm]) -> Spot {
        let tails = forms.compactMap { form -> Spot? in if case let .arrow(from, _) = form { return from } else { return nil } }
        if tails.count == forms.count, let first = tails.first, tails.allSatisfy({ $0 == first }) { return first }
        let body = forms.first { form in
            switch form {
            case .polygon, .blob, .oval, .outline: return true
            default: return false
            }
        }
        if let place = body?.place { return place }
        let corners = forms.flatMap(\.corners)
        return corners.isEmpty ? .origin : corners.reduce(.origin, +) / Double(corners.count)
    }
}
