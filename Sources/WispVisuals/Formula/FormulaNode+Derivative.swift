/// Derivatives by rule, so that a tangent is exact and not measured.
extension FormulaNode {
    /// With respect to one name, so many times. Everything else on the board counts as constant.
    func derivative(by name: String, order: Int = 1) throws -> FormulaNode {
        try (0 ..< order).reduce(self) { node, _ in
            var derivation = Derivation(name: name)
            let slope = try derivation.slope(of: node)
            guard slope.size <= Derivation.most else { throw FormulaError.tooLong }
            return slope
        }
    }
}

private struct Derivation {
    /// A derivative with more parts than this takes longer than anybody wants to wait.
    static let most = 1500

    let name: String
    private var visited = 0

    init(name: String) { self.name = name }

    mutating func slope(of node: FormulaNode) throws -> FormulaNode {
        visited += 1
        guard visited <= Self.most else { throw FormulaError.tooLong }
        switch node {
        case .number: return .number(0)
        case let .name(own): return .number(own == name ? 1 : 0)
        case let .negated(inner): return try -slope(of: inner)
        case let .binary(operation, left, right):
            return try Self.slope(operation, left, right, slope(of: left), slope(of: right))
        case let .call(function, arguments): return try slope(function, arguments)
        case let .derivative(function, order, argument):
            return try .derivative(function, order: order + 1, argument) * slope(of: argument)
        case .factorial, .pair:
            guard node.freeNames.contains(name) else { return .number(0) }
            throw FormulaError.noDerivative(node.isPair ? "a place" : "a factorial")
        case let .sum(index, from, to, body):
            guard !from.freeNames.contains(name), !to.freeNames.contains(name) else { throw FormulaError.noDerivative(FormulaWords.sum) }
            let inside = try slope(of: body)
            return inside == .number(0) ? inside : .sum(index, from: from, to: to, inside)
        }
    }

    private static func slope(
        _ operation: FormulaNode.Operation, _ u: FormulaNode, _ v: FormulaNode, _ du: FormulaNode, _ dv: FormulaNode
    ) throws -> FormulaNode {
        switch operation {
        case .plus: return du + dv
        case .minus: return du - dv
        case .times: return du * v + u * dv
        case .over: return dv == .number(0) ? du / v : (du * v - u * dv) / (v ^ .number(2))
        case .power:
            if dv == .number(0) { return v * (u ^ v.lowered) * du }
            // `e^x`, also when something else on the board is called e.
            if u == .name(FormulaWords.epsilon) { return .binary(.power, u, v) * dv }
            if du == .number(0) { return .binary(.power, u, v) * .call("ln", [u]) * dv }
            return .binary(.power, u, v) * (dv * .call("ln", [u]) + v * du / u)
        }
    }

    private mutating func slope(_ function: String, _ arguments: [FormulaNode]) throws -> FormulaNode {
        guard let u = arguments.first else { throw FormulaError.wrongArguments(function) }
        guard let own = Function.named(function) else {
            guard arguments.contains(where: { $0.freeNames.contains(name) }) else { return .number(0) }
            // A function on the board. Vectors and matrices do not get here, because curves are made of numbers.
            guard arguments.count == 1, !FormulaWords.measures.contains(function) else { throw FormulaError.noDerivative(function) }
            return try .derivative(function, order: 1, u) * slope(of: u)
        }
        // On each side of a corner the sign stays what it is.
        guard own != .side else { return .number(0) }
        let du = try slope(of: u)
        guard own.takesTwo else { return du == .number(0) ? du : try outer(own, u) * du }
        guard arguments.count == 2 else { throw FormulaError.wrongArguments(function) }
        let v = arguments[1], dv = try slope(of: v)
        switch own {
        case .min: return (du + dv - side(u - v) * (du - dv)) / .number(2)
        case .max: return (du + dv + side(u - v) * (du - dv)) / .number(2)
        case .mod where dv == .number(0): return du + jumping(at: .binary(.over, u, v))
        case .atan2: return (du * v - u * dv) / ((u ^ .number(2)) + (v ^ .number(2)))
        default: throw FormulaError.noDerivative(function)
        }
    }

    // MARK: - Corners and jumps

    /// The sign of u, and at a corner the one that u has right beside it. `Function.agreed` then compares both sides.
    private func side(_ u: FormulaNode) -> FormulaNode {
        .call(Function.side.rawValue, [u, u.replacing(name, with: .binary(.plus, .name(name), .name(FormulaWords.hair)))])
    }

    /// Zero, but no value where u is whole: a step is level everywhere else, and has no slope where it jumps.
    private func jumping(at u: FormulaNode) -> FormulaNode { .binary(.over, .number(0), .binary(.minus, u, .call("floor", [u]))) }

    private func outer(_ function: Function, _ u: FormulaNode) throws -> FormulaNode {
        let (one, two) = (FormulaNode.number(1), FormulaNode.number(2))
        func call(_ function: Function) -> FormulaNode { .call(function.rawValue, [u]) }
        switch function {
        case .sin: return call(.cos)
        case .cos: return -call(.sin)
        case .tan: return call(.sec) ^ two
        case .sec: return call(.sec) * call(.tan)
        case .csc: return -(call(.csc) * call(.cot))
        case .cot: return -(call(.csc) ^ two)
        case .asin: return one / .call("sqrt", [one - (u ^ two)])
        case .acos: return -(one / .call("sqrt", [one - (u ^ two)]))
        case .atan: return one / (one + (u ^ two))
        case .sinh: return call(.cosh)
        case .cosh: return call(.sinh)
        case .tanh: return one - (call(.tanh) ^ two)
        case .exp: return call(.exp)
        case .ln: return one / u
        case .log2: return one / (u * .call("ln", [two]))
        case .log10: return one / (u * .call("ln", [.number(10)]))
        case .sqrt: return one / (two * call(.sqrt))
        case .cbrt: return one / (.number(3) * (call(.cbrt) ^ two))
        case .abs: return side(u)
        case .sign: return .binary(.over, .number(0), u)
        case .floor, .ceil: return jumping(at: u)
        case .round: return jumping(at: .binary(.plus, u, .number(0.5)))
        case .atan2, .min, .max, .mod, .side, .agreed: throw FormulaError.noDerivative(function.rawValue)
        }
    }
}

// Leaves out what adds nothing. It keeps second derivatives short, and `x^1` free of a power of zero.
private extension FormulaNode {
    var isPair: Bool { if case .pair = self { return true } else { return false } }

    /// One less, as an exponent. A fraction stays one, so that `x^(2/3)` has a slope on both sides.
    var lowered: FormulaNode {
        guard let (top, bottom) = fraction, bottom > 1 else { return self - .number(1) }
        return .binary(.over, .number(Double(top - bottom)), .number(Double(bottom)))
    }

    static prefix func - (node: FormulaNode) -> FormulaNode { node == .number(0) ? node : .negated(node) }

    static func + (left: FormulaNode, right: FormulaNode) -> FormulaNode {
        left == .number(0) ? right : right == .number(0) ? left : .binary(.plus, left, right)
    }

    static func - (left: FormulaNode, right: FormulaNode) -> FormulaNode {
        if case let (.number(a), .number(b)) = (left, right) { return .number(a - b) }
        return right == .number(0) ? left : left == .number(0) ? .negated(right) : .binary(.minus, left, right)
    }

    static func * (left: FormulaNode, right: FormulaNode) -> FormulaNode {
        if left == .number(0) || right == .number(0) { return .number(0) }
        return left == .number(1) ? right : right == .number(1) ? left : .binary(.times, left, right)
    }

    static func / (left: FormulaNode, right: FormulaNode) -> FormulaNode {
        left == .number(0) ? left : right == .number(1) ? left : .binary(.over, left, right)
    }

    static func ^ (left: FormulaNode, right: FormulaNode) -> FormulaNode {
        right == .number(0) ? .number(1) : right == .number(1) ? left : .binary(.power, left, right)
    }
}
