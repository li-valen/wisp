/// A place made ready to be worked out many times.
struct PlaceProgram: Equatable, Sendable {
    let across: Program, up: Program

    init(_ place: Place, in scope: FormulaScope) throws {
        switch place.value {
        case let .pair(across, up):
            self.across = try FormulaCompiler.number(across.node, in: scope)
            self.up = try FormulaCompiler.number(up.node, in: scope)
        case let .named(formula):
            guard try FormulaCompiler.sort(of: formula.node, in: scope) == .place else { throw FormulaError.notAPlace(formula.source) }
            (across, up) = try FormulaCompiler.place(formula.node, in: scope)
        }
    }

    func spot(_ slots: [Double]) -> Spot { Spot(across.value(slots: slots), up.value(slots: slots)) }
}

struct SpanProgram: Equatable, Sendable {
    let from: Program, to: Program

    init(_ span: StageSpan, in scope: FormulaScope) throws {
        from = try FormulaCompiler.number(span.from.node, in: scope)
        to = try FormulaCompiler.number(span.to.node, in: scope)
    }

    func ends(_ slots: [Double]) -> (Double, Double) { (from.value(slots: slots), to.value(slots: slots)) }
}

/// How a thing is made from the numbers of its board, with all names looked up.
enum Recipe: Equatable, Sendable {
    enum Course: Equatable, Sendable { case line, path, polygon, blob }

    case number(Program)
    case dot(PlaceProgram)
    case curve(Program, SpanProgram?)
    case trail(Program, Program, SpanProgram?)
    /// `1/n 1..20`: a dot for every whole number. The second program is for the way up of dots with two coordinates.
    case terms(Program, Program?, SpanProgram)
    case contour(Program)
    case field(Program, Program)
    case arrow(PlaceProgram?, PlaceProgram)
    case course(Course, [PlaceProgram])
    case circle(PlaceProgram, Program)
    case angle(PlaceProgram, PlaceProgram, PlaceProgram)
    case area(Program, Program?, SpanProgram)
    case bars(Program, SpanProgram, Program, BarRule)
    case text(PlaceProgram)
    case matrix([Program])
    case span(PlaceProgram)
    case stamp(String, PlaceProgram, Program?)

    /// The numbers beside the picture add up as many terms, and both have to be about the same bars.
    static let mostBars = Program.mostTerms

    // MARK: - At one moment

    func form(_ slots: [Double]) -> StageForm {
        switch self {
        case let .number(program): return .number(program.value(slots: slots))
        case let .dot(place): return .dot(place.spot(slots))
        case let .curve(program, span):
            let ends = span?.ends(slots)
            return .graph(Graph(program: program, slots: slots, from: ends?.0, to: ends?.1))
        case let .trail(across, up, span):
            let (from, to) = span?.ends(slots) ?? (0, 2 * .pi)
            return .trail(Trail(across: across, up: up, slots: slots, from: from, to: to))
        case let .terms(first, up, span):
            let (from, to) = span.ends(slots)
            guard let up else {
                var graph = Graph(program: first, slots: slots, from: min(from, to), to: max(from, to))
                graph.isCounted = true
                return .graph(graph)
            }
            var trail = Trail(across: first, up: up, slots: slots, from: from, to: to)
            trail.isCounted = true
            return .trail(trail)
        case let .contour(program): return .contour(SpotFormula(program: program, slots: slots))
        case let .field(across, up): return .field(SpotFormula(program: across, slots: slots), SpotFormula(program: up, slots: slots))
        case let .arrow(from, to): return .arrow(from: from?.spot(slots) ?? .origin, to: to.spot(slots))
        case let .course(course, places): return Self.form(course, places.map { $0.spot(slots) })
        case let .circle(center, radius):
            let radius = abs(radius.value(slots: slots))
            return .oval(center.spot(slots), Spot(radius, 0), Spot(0, radius))
        case let .angle(first, corner, last): return .angle(first.spot(slots), at: corner.spot(slots), last.spot(slots))
        case let .area(top, bottom, span):
            let (from, to) = span.ends(slots)
            func graph(_ program: Program) -> Graph { Graph(program: program, slots: slots, from: min(from, to), to: max(from, to)) }
            return .area(graph(top), bottom.map(graph))
        case let .bars(program, span, count, rule): return .bars(Self.bars(program, span.ends(slots), count.value(slots: slots), rule, slots))
        case let .text(place): return .text(place.spot(slots))
        case let .matrix(entries):
            let values = entries.map { $0.value(slots: slots) }
            return .grid(LinearMap(values[0], values[1], values[2], values[3]))
        case let .span(place): return .span(place.spot(slots))
        case let .stamp(name, place, size): return .stamp(name, place.spot(slots), size: size?.value(slots: slots) ?? 1, angle: 0)
        }
    }

    private static func form(_ course: Course, _ spots: [Spot]) -> StageForm {
        switch course {
        case .line: return .line(spots)
        case .path: return .path(spots)
        case .polygon: return .polygon(spots)
        case .blob: return .blob(spots)
        }
    }

    private static func bars(_ program: Program, _ ends: (Double, Double), _ count: Double, _ rule: BarRule, _ slots: [Double]) -> [StageForm.Bar] {
        guard count.isFinite, count < Double(mostBars) + 1, ends.0.isFinite, ends.1.isFinite else { return [] }
        let number = max(1, Int(max(0, count).rounded(.down)))
        let width = (ends.1 - ends.0) / Double(number)
        let offset = rule == .left ? 0 : rule == .mid ? 0.5 : 1
        let heights = program.values(at: (0 ..< number).map { ends.0 + (Double($0) + offset) * width }, slots: slots)
        return heights.enumerated().filter { $1.isFinite }.map { index, height in
            StageForm.Bar(from: ends.0 + Double(index) * width, to: ends.0 + Double(index + 1) * width, height: height)
        }
    }

    /// How many slots the thing fills for others that name it: one for a number, two for a place, four for a matrix.
    var slotCount: Int {
        switch self {
        case .number: return 1
        case .matrix: return 4
        case .dot, .arrow, .course, .circle, .angle, .text, .span, .stamp: return 2
        case .curve, .trail, .terms, .contour, .field, .area, .bars: return 0
        }
    }
}

// MARK: - From what was written

extension Recipe {
    /// Finds out what a thing is and looks up all the names in it. `scope` holds what it can refer to.
    init(_ thing: Thing, in scope: FormulaScope) throws {
        func number(_ formula: Formula) throws -> Program { try FormulaCompiler.number(formula.node, in: scope) }
        func place(_ place: Place) throws -> PlaceProgram { try PlaceProgram(place, in: scope) }
        switch thing.shape {
        case let .formula(formula, span):
            let recipe = try Self.written(formula, span, in: scope)
            // Nobody asks for a dashed number, but for the line across the board at that height.
            if case .number = recipe, thing.look.isDashed { self = try Self.level(formula, in: scope) } else { self = recipe }
        case let .pair(across, up, span): self = try Self.pair(across, up, span, in: scope)
        case let .equation(formula): self = .contour(try FormulaCompiler.number(formula.node, over: [FormulaWords.across, FormulaWords.up], in: scope))
        case let .arrow(from, to): self = .arrow(try from.map(place), try place(to))
        case let .line(places): self = .course(.line, try places.map(place))
        case let .path(places): self = .course(Self.isStraight(places) ? .line : .path, try places.map(place))
        case let .polygon(places): self = .course(.polygon, try places.map(place))
        case let .blob(places): self = .course(.blob, try places.map(place))
        case let .circle(center, radius): self = .circle(try place(center), try number(radius))
        case let .angle(first, corner, last): self = .angle(try place(first), try place(corner), try place(last))
        case let .area(top, bottom, span):
            self = .area(try Self.curve(top, in: scope), try bottom.map { try Self.curve($0, in: scope) }, try SpanProgram(span, in: scope))
        case let .bars(formula, span, count, rule):
            self = .bars(try Self.curve(formula, in: scope), try SpanProgram(span, in: scope), try number(count), rule)
        case let .text(at): self = .text(try place(at))
        case let .matrix(a, b, c, d): self = .matrix(try [a, b, c, d].map(number))
        case let .span(along): self = .span(try place(along))
        case let .stamp(name, at, size): self = .stamp(name, try place(at), try size.map(number))
        }
    }

    /// A path is drawn smooth, like one that somebody walks. One that ends where it began goes around a shape with corners, and one that only runs
    /// across and up has corners as well, as the sign of a right angle does.
    private static func isStraight(_ places: [Place]) -> Bool {
        if places.count > 3, places.first?.source == places.last?.source { return true }
        let spots = places.compactMap(\.constant), ways = zip(spots, spots.dropFirst()).map { $1 - $0 }
        guard spots.count == places.count, ways.count > 1 else { return false }
        return ways.allSatisfy { $0.x == 0 || $0.y == 0 }
    }

    /// The variables that a formula runs over. t is only one while nothing on the board is called t.
    static func variables(in names: Set<String>, _ scope: FormulaScope) -> Set<String> {
        names.intersection(FormulaWords.variables).filter { scope.meanings[$0] == nil }
    }

    /// The name that counts in a formula with a range, unless it runs over x, y or t. It is that also when the board has a number of that name.
    private static func counter(in names: Set<String>, _ span: StageSpan?, _ scope: FormulaScope) -> String? {
        guard span != nil, variables(in: names, scope).isEmpty else { return nil }
        let counters = names.intersection(StageNumber.counters)
        return counters.count == 1 ? counters.first : nil
    }

    private static func level(_ formula: Formula, in scope: FormulaScope) throws -> Recipe {
        .contour(try FormulaCompiler.number(.binary(.minus, .name(FormulaWords.up), formula.node), over: [FormulaWords.across, FormulaWords.up], in: scope))
    }

    /// `u,sin(u) 0..t` runs over u when nothing on the board has that name. Claude takes another letter where t is a number already.
    private static func runner(in names: Set<String>, _ span: StageSpan?, _ scope: FormulaScope) -> String? {
        let unknown = names.subtracting(FormulaWords.variables).subtracting([FormulaWords.epsilon]).filter { scope.meanings[$0] == nil }
        return span != nil && unknown.count == 1 && variables(in: names, scope).isEmpty ? unknown.first : nil
    }

    private static func written(_ formula: Formula, _ span: StageSpan?, in scope: FormulaScope) throws -> Recipe {
        if let span, let counter = counter(in: formula.names, span, scope) {
            return .terms(try FormulaCompiler.number(formula.node, over: [counter], in: scope, budget: .number), nil, try SpanProgram(span, in: scope))
        }
        if let span, let runner = runner(in: formula.names, span, scope) {
            return .curve(try FormulaCompiler.number(formula.node, over: [runner], in: scope), try SpanProgram(span, in: scope))
        }
        let node = readingCurves(formula.node, in: scope)
        let variables = variables(in: node.freeNames, scope)
        guard variables.count <= 1, variables.first != FormulaWords.up else {
            throw StageLineError("a formula in x and y needs an equals sign, or two parts with a comma")
        }
        if let variable = variables.first {
            return .curve(try FormulaCompiler.number(node, over: [variable], in: scope), try span.map { try SpanProgram($0, in: scope) })
        }
        if try FormulaCompiler.sort(of: formula.node, in: scope) == .place {
            return .dot(try PlaceProgram(Place(source: formula.source, value: .named(formula)), in: scope))
        }
        // `1 0..2` is as high everywhere, as a step is.
        if let span { return .curve(try FormulaCompiler.number(node, over: [FormulaWords.across], in: scope), try SpanProgram(span, in: scope)) }
        return .number(try FormulaCompiler.number(formula.node, in: scope))
    }

    /// `f+g` and `2f` are about the curves at every x. Only a formula that says nothing of y and t can mean that.
    private static func readingCurves(_ node: FormulaNode, in scope: FormulaScope) -> FormulaNode {
        let names = node.freeNames
        guard variables(in: names, scope).isSubset(of: [FormulaWords.across]) else { return node }
        return names.sorted().reduce(node) { node, name in
            guard name != FormulaWords.epsilon, case .curve(_, over: FormulaWords.across)? = scope.meanings[name] else { return node }
            return node.replacing(name, with: .call(name, [.name(FormulaWords.across)]))
        }
    }

    private static func pair(_ across: Formula, _ up: Formula, _ span: StageSpan?, in scope: FormulaScope) throws -> Recipe {
        if let span, let counter = counter(in: across.names.union(up.names), span, scope) {
            let programs = try [across, up].map { try FormulaCompiler.number($0.node, over: [counter], in: scope, budget: .number) }
            return .terms(programs[0], programs[1], try SpanProgram(span, in: scope))
        }
        if let span, let runner = runner(in: across.names.union(up.names), span, scope) {
            let programs = try [across, up].map { try FormulaCompiler.number($0.node, over: [runner], in: scope) }
            return .trail(programs[0], programs[1], try SpanProgram(span, in: scope))
        }
        let scope = freeing(FormulaWords.along, for: [across, up], in: scope), variables = variables(in: across.names.union(up.names), scope)
        if variables.isEmpty { return .dot(try PlaceProgram(Place(source: "", value: .pair(across, up)), in: scope)) }
        let isPath = variables == [FormulaWords.along]
        guard isPath || !variables.contains(FormulaWords.along) else { throw StageLineError("it mixes t with x and y") }
        let names = isPath ? [FormulaWords.along] : [FormulaWords.across, FormulaWords.up]
        let programs = try [across, up].map { try FormulaCompiler.number($0.node, over: names, in: scope) }
        return isPath ? .trail(programs[0], programs[1], try span.map { try SpanProgram($0, in: scope) }) : .field(programs[0], programs[1])
    }

    /// A text or a triangle may be called t, and `cos(t),sin(t)` still runs over t: that only makes sense there.
    private static func freeing(_ name: String, for formulas: [Formula], in scope: FormulaScope) -> FormulaScope {
        guard let meaning = scope.meanings[name], formulas.contains(where: { $0.names.contains(name) }) else { return scope }
        if case .number = meaning { return scope }
        // `len(t),0` is about the thing.
        guard formulas.contains(where: { (try? FormulaCompiler.number($0.node, in: scope)) == nil }) else { return scope }
        var free = scope
        free.meanings[name] = nil
        return free
    }

    /// A curve by its name or as a formula in x.
    private static func curve(_ formula: Formula, in scope: FormulaScope) throws -> Program {
        if case let .name(name) = formula.node, case .curve? = scope.meanings[name] {
            return try FormulaCompiler.number(.call(name, [.name(FormulaWords.across)]), over: [FormulaWords.across], in: scope)
        }
        return try FormulaCompiler.number(readingCurves(formula.node, in: scope), over: [FormulaWords.across], in: scope)
    }

    /// What the name of the thing means in the formulas of others.
    func meaning(of thing: Thing, slot: Int, in scope: FormulaScope) -> FormulaScope.Meaning? {
        switch (self, thing.shape) {
        case (.number, _): return .number(slot: slot)
        case (.matrix, _): return .matrix(slot: slot)
        case let (.curve, .formula(formula, _)):
            let node = Self.readingCurves(formula.node, in: scope)
            return .curve(node, over: Self.variables(in: node.freeNames, scope).first ?? FormulaWords.across)
        case let (.terms(_, nil, _), .formula(formula, span)):
            return Self.counter(in: formula.names, span, scope).map { .curve(formula.node, over: $0) }
        case let (.trail, .pair(across, up, _)): return .path(across.node, up.node)
        default: return slotCount == 2 ? .place(slot: slot) : nil
        }
    }
}
