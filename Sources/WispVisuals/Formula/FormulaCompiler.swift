import Foundation

/// What the names in a formula stand for on one board.
struct FormulaScope {
    enum Meaning {
        case number(slot: Int)
        /// Two slots: across, then up.
        case place(slot: Int)
        /// Four slots: the first row, then the second.
        case matrix(slot: Int)
        /// A curve, by its height over a variable.
        case curve(FormulaNode, over: String)
        /// A path, by its two coordinates over t.
        case path(FormulaNode, FormulaNode)
    }

    var meanings: [String: Meaning] = [:]
}

/// Turns a formula into a program. Names are looked up once, here, so a frame of a movement never looks for anything.
struct FormulaCompiler {
    enum Sort { case number, place }

    private static let mostSteps = 1500
    private static let mostLocals = 160
    private static let mostCalls = 12

    /// The variables of the formula itself take the first locals.
    private struct Names {
        var locals: [String: Int]
        /// The functions that are being worked out, to find one that calls itself.
        var calls: [String] = []
    }

    private let scope: FormulaScope
    private var operations: [Program.Operation] = []
    private var localCount: Int
    /// Steps that are run for one value, with sums as far as their ends are written out. `Program.Budget` looks after the others.
    private var work = 0
    private var repeats = 1
    private let budget: Program.Budget

    // MARK: - Entrances

    /// `budget` is that of a number, a curve or a field, by how many variables there are, unless it is given.
    static func number(_ node: FormulaNode, over variables: [String] = [], in scope: FormulaScope, budget: Program.Budget? = nil) throws -> Program {
        try program(over: variables, in: scope, budget ?? [.number, .curve, .field][min(variables.count, 2)]) { try $0.emit(node, $1) }
    }

    /// The two coordinates of a place such as `u+v` or `T(u)`.
    static func place(_ node: FormulaNode, in scope: FormulaScope) throws -> (Program, Program) {
        (try program(over: [], in: scope, .number) { try $0.emit(node, part: 0, $1) }, try program(over: [], in: scope, .number) { try $0.emit(node, part: 1, $1) })
    }

    static func sort(of node: FormulaNode, in scope: FormulaScope) throws -> Sort {
        try FormulaCompiler(scope: scope, localCount: 0, budget: .number).sort(of: node, Names(locals: [:]))
    }

    private static func program(
        over variables: [String], in scope: FormulaScope, _ budget: Program.Budget, _ work: (inout FormulaCompiler, Names) throws -> Void
    ) throws -> Program {
        var compiler = FormulaCompiler(scope: scope, localCount: variables.count, budget: budget)
        let locals = Dictionary(uniqueKeysWithValues: variables.enumerated().map { ($1, $0) })
        try work(&compiler, Names(locals: locals))
        return Program(operations: compiler.operations, localCount: compiler.localCount, stackSize: compiler.operations.count + 2, budget: budget)
    }

    private init(scope: FormulaScope, localCount: Int, budget: Program.Budget) { (self.scope, self.localCount, self.budget) = (scope, localCount, budget) }

    // MARK: - Numbers or places

    private func sort(of node: FormulaNode, _ names: Names) throws -> Sort {
        switch node {
        case .number, .factorial, .sum: return .number
        case .pair: return .place
        case let .name(name):
            if names.locals[name] == nil, case .place? = scope.meanings[name] { return .place }
            return .number
        case let .negated(inner): return try sort(of: inner, names)
        case let .binary(operation, left, right):
            let (first, second) = (try sort(of: left, names), try sort(of: right, names))
            switch operation {
            case .plus, .minus:
                guard first == second else { throw FormulaError.notAPlace("one side of a sum") }
                return first
            case .times:
                guard first == .number || second == .number else { throw FormulaError.notANumber("one side of a product") }
                return first == .place || second == .place ? .place : .number
            case .over, .power:
                guard second == .number, operation == .over || first == .number else { throw FormulaError.notANumber("part of it") }
                return first
            }
        case let .derivative(name, _, _):
            if case .path? = scope.meanings[name] { return .place }
            return .number
        case let .call(name, arguments):
            switch scope.meanings[name] {
            case .matrix, .path: return .place
            case .number: return try arguments.first.map { try sort(of: $0, names) } ?? .number  // a number in front of brackets
            case .place, .curve, nil: return .number
            }
        }
    }

    // MARK: - Steps

    private mutating func add(_ operation: Program.Operation) throws {
        operations.append(operation)
        work += repeats
        guard operations.count <= Self.mostSteps, work <= budget.rawValue else { throw FormulaError.tooLong }
    }

    private mutating func newLocal() throws -> Int {
        guard localCount < Self.mostLocals else { throw FormulaError.tooLong }
        // The first two are filled in from outside.
        let local = max(localCount, 2)
        localCount = local + 1
        return local
    }

    private mutating func emit(_ node: FormulaNode, _ names: Names) throws {
        switch node {
        case let .number(value): try add(.push(value))
        case let .name(name): try emit(name: name, names)
        case let .negated(inner):
            try emit(inner, names)
            try add(.negate)
        case let .factorial(inner):
            try emit(inner, names)
            try add(.factorial)
        case let .binary(operation, left, right):
            guard try sort(of: node, names) == .number else { throw FormulaError.notANumber("part of it") }
            try emit(left, operation, right, names)
        case let .sum(index, from, to, body): try emitSum(index, from, to, body, names)
        case .pair: throw FormulaError.notANumber("part of it")
        case let .call(name, arguments): try emitCall(name, arguments, names)
        case let .derivative(name, order, argument):
            guard case let .curve(body, variable)? = scope.meanings[name] else { throw FormulaError.noDerivative(name) }
            try emitBody(try body.derivative(by: variable, order: order), of: name, at: argument, over: variable, names)
        }
    }

    private mutating func emit(_ left: FormulaNode, _ operation: FormulaNode.Operation, _ right: FormulaNode, _ names: Names) throws {
        if operation == .power, left == .name(FormulaWords.epsilon), names.locals[FormulaWords.epsilon] == nil, case .number? = scope.meanings[FormulaWords.epsilon] {
            let others = right.freeNames
            // `e^2` is the square of the thing called e. With other things in the exponent nobody knows which of the two is meant.
            guard others.isEmpty || others.contains(where: { FormulaWords.variables.contains($0) && names.locals[$0] != nil }) else { throw FormulaError.unclearEpsilon }
            if !others.isEmpty { try add(.push(M_E)) } else { try emit(left, names) }
        } else {
            try emit(left, names)
        }
        if operation == .power, let (top, bottom) = right.fraction, bottom > 1, !bottom.isMultiple(of: 2) { return try add(.root(top: top, bottom: bottom)) }
        try emit(right, names)
        try add(Self.step(for: operation))
    }

    private static func step(for operation: FormulaNode.Operation) -> Program.Operation {
        switch operation {
        case .plus: return .add
        case .minus: return .subtract
        case .times: return .multiply
        case .over: return .divide
        case .power: return .power
        }
    }

    private mutating func emit(name: String, _ names: Names) throws {
        if let local = names.locals[name] { return try add(.local(local)) }
        if case let .number(slot)? = scope.meanings[name] { return try add(.slot(slot)) }
        if let constant = FormulaWords.constants[name] { return try add(.push(constant)) }
        switch scope.meanings[name] {
        case .place: throw FormulaError.notANumber(name)
        case .matrix, .curve, .path: throw FormulaError.wrongArguments(name)
        case .number, nil: throw FormulaError.unknownName(name)
        }
    }

    private mutating func emitCall(_ name: String, _ arguments: [FormulaNode], _ names: Names) throws {
        if let function = Function.named(name) {
            for argument in arguments { try emit(argument, names) }
            return try add(function.takesTwo ? .two(function) : .one(function))
        }
        if FormulaWords.measures.contains(name) { return try emitMeasure(name, arguments, names) }
        guard arguments.count == 1 else { throw FormulaError.wrongArguments(name) }
        switch scope.meanings[name] {
        case let .curve(body, variable): try emitBody(body, of: name, at: arguments[0], over: variable, names)
        case .number: // `a(b+c)` is a product
            try emit(name: name, names)
            try emit(arguments[0], names)
            try add(.multiply)
        case .place, .matrix, .path: throw FormulaError.notANumber(name)
        case nil: throw FormulaError.unknownName(name)
        }
    }

    /// Works out the argument once, keeps it in a place of its own, and runs the function on it. So the names inside a function
    /// never meet those around the call.
    private mutating func emitBody(_ body: FormulaNode, of name: String, at argument: FormulaNode, over variable: String, _ names: Names) throws {
        guard !names.calls.contains(name) else { throw FormulaError.circular(name) }
        guard names.calls.count < Self.mostCalls else { throw FormulaError.tooLong }
        try emit(argument, names)
        let local = try newLocal()
        try add(.store(local))
        let inside = Names(locals: [variable: local], calls: names.calls + [name])
        guard body.freeNames.contains(FormulaWords.hair) else { return try emit(body, inside) }
        // A slope with corners in it: once with a look a hair further to the right, and once to the left.
        let hair = try newLocal()
        try [.local(local), .one(.abs), .push(1e-7), .multiply, .push(1e-9), .add, .store(hair)].forEach { try add($0) }
        let sides = Names(locals: [variable: local, FormulaWords.hair: hair], calls: inside.calls)
        try emit(body, sides)
        try [.local(hair), .negate, .store(hair)].forEach { try add($0) }
        try emit(body, sides)
        try add(.two(.agreed))
    }

    private mutating func emitSum(_ index: String, _ from: FormulaNode, _ to: FormulaNode, _ body: FormulaNode, _ names: Names) throws {
        try emit(from, names)
        try emit(to, names)
        let local = try newLocal()
        // One that reads nothing else that changes from value to value only has to add what is new, as in the partial sums of a series.
        let isSteady = body.freeNames.subtracting([index]).isDisjoint(with: names.locals.keys)
        let kept = isSteady ? try (0 ..< 4).map { _ in try newLocal() }.first : nil
        let start = operations.count
        try add(.sum(local: local, length: 0, kept: kept))
        let before = repeats
        repeats *= try Self.terms(from, to)
        try emit(body, Names(locals: names.locals.merging([index: local]) { $1 }, calls: names.calls))
        repeats = before
        operations[start] = .sum(local: local, length: operations.count - start - 1, kept: kept)
    }

    /// As many as there are when both ends are written out.
    private static func terms(_ from: FormulaNode, _ to: FormulaNode) throws -> Int {
        guard case let (.number(first), .number(last)) = (from, to), abs(first) < 1e9, abs(last) < 1e9 else { return 1 }
        let count = max(1, Int(last - first) + 1)
        guard count <= Program.mostTerms else { throw FormulaError.tooManyTerms }
        return count
    }

    /// `len(u)`, `dot(u,v)`, `det(u,v)`, `det(T)`
    private mutating func emitMeasure(_ name: String, _ arguments: [FormulaNode], _ names: Names) throws {
        if name == "det", arguments.count == 1, case let .name(matrix) = arguments[0], case let .matrix(slot)? = scope.meanings[matrix] {
            return try [.slot(slot), .slot(slot + 3), .multiply, .slot(slot + 1), .slot(slot + 2), .multiply, .subtract].forEach { try add($0) }
        }
        let isLength = name == "len"
        guard arguments.count == (isLength ? 1 : 2) else { throw FormulaError.wrongArguments(name) }
        let (u, v) = (arguments[0], arguments[isLength ? 0 : 1])
        try emit(u, part: 0, names)
        try emit(v, part: name == "det" ? 1 : 0, names)
        try add(.multiply)
        try emit(u, part: 1, names)
        try emit(v, part: name == "det" ? 0 : 1, names)
        try add(.multiply)
        try add(name == "det" ? .subtract : .add)
        if isLength { try add(.one(.sqrt)) }
    }

    // MARK: - One coordinate of a place

    private mutating func emit(_ node: FormulaNode, part: Int, _ names: Names) throws {
        guard try sort(of: node, names) == .place else { throw FormulaError.notAPlace("part of it") }
        switch node {
        case let .name(name):
            guard case let .place(slot)? = scope.meanings[name] else { throw FormulaError.notAPlace(name) }
            try add(.slot(slot + part))
        case let .negated(inner):
            try emit(inner, part: part, names)
            try add(.negate)
        case let .binary(operation, left, right):
            if try sort(of: left, names) == .place { try emit(left, part: part, names) } else { try emit(left, names) }
            if try sort(of: right, names) == .place { try emit(right, part: part, names) } else { try emit(right, names) }
            try add(Self.step(for: operation))
        case let .call(name, arguments): try emitPlace(name, arguments, part: part, order: 0, names)
        case let .derivative(name, order, argument): try emitPlace(name, [argument], part: part, order: order, names)
        case let .pair(across, up): try emit(part == 0 ? across : up, names)
        case .number, .factorial, .sum: throw FormulaError.notAPlace("part of it")
        }
    }

    /// `T(u)`, or the place on a path, `c(1)`, or its velocity, `c'(1)`.
    private mutating func emitPlace(_ name: String, _ arguments: [FormulaNode], part: Int, order: Int, _ names: Names) throws {
        if case .matrix? = scope.meanings[name], arguments.count == 2 { // `T(1,0)`
            return try emitPlace(name, [.pair(arguments[0], arguments[1])], part: part, order: order, names)
        }
        guard arguments.count == 1 else { throw FormulaError.wrongArguments(name) }
        switch scope.meanings[name] {
        case let .matrix(slot) where order == 0:
            for column in 0 ... 1 {
                try add(.slot(slot + part * 2 + column))
                try emit(arguments[0], part: column, names)
                try add(.multiply)
            }
            try add(.add)
        case .number where order == 0:
            try emit(name: name, names)
            try emit(arguments[0], part: part, names)
            try add(.multiply)
        case let .path(across, up):
            let body = try (part == 0 ? across : up).derivative(by: FormulaWords.along, order: order)
            try emitBody(body, of: name, at: arguments[0], over: FormulaWords.along, names)
        default: throw FormulaError.notAPlace(name)
        }
    }
}
