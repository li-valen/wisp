/// Derivatives by rule, so that a tangent is exact and not measured.
extension FormulaNode {
    /// With respect to one name. Everything else on the board counts as constant.
    func derivative(by name: String) throws -> FormulaNode {
        guard freeNames.contains(name) else { return .number(0) }
        switch self {
        case .number: return .number(0)
        case .name: return .number(1)
        case let .negated(node): return try -node.derivative(by: name)
        case let .binary(operation, left, right):
            return try Self.derivative(operation, left, right, left.derivative(by: name), right.derivative(by: name))
        case let .call(function, arguments): return try Self.derivative(function, arguments, by: name)
        case let .derivative(function, order, argument):
            return try .derivative(function, order: order + 1, argument) * argument.derivative(by: name)
        case .factorial: throw FormulaError.noDerivative("a factorial")
        case .pair: throw FormulaError.noDerivative("a place")
        case let .sum(index, from, to, body):
            guard !from.freeNames.contains(name), !to.freeNames.contains(name) else { throw FormulaError.noDerivative(FormulaWords.sum) }
            return .sum(index, from: from, to: to, try body.derivative(by: name))
        }
    }

    private static func derivative(
        _ operation: Operation, _ u: FormulaNode, _ v: FormulaNode, _ du: FormulaNode, _ dv: FormulaNode
    ) throws -> FormulaNode {
        switch operation {
        case .plus: return du + dv
        case .minus: return du - dv
        case .times: return du * v + u * dv
        case .over: return dv == .number(0) ? du / v : (du * v - u * dv) / (v ^ .number(2))
        case .power:
            if dv == .number(0) { return v * (u ^ (v - .number(1))) * du }
            if du == .number(0) { return .binary(.power, u, v) * .call("ln", [u]) * dv }
            return .binary(.power, u, v) * (dv * .call("ln", [u]) + v * du / u)
        }
    }

    private static func derivative(_ name: String, _ arguments: [FormulaNode], by variable: String) throws -> FormulaNode {
        guard let u = arguments.first else { throw FormulaError.wrongArguments(name) }
        let du = try u.derivative(by: variable)
        guard let function = Function.named(name) else {
            // A function on the board. Vectors and matrices do not get here, because curves are made of numbers.
            guard arguments.count == 1, !FormulaWords.measures.contains(name) else { throw FormulaError.noDerivative(name) }
            return .derivative(name, order: 1, u) * du
        }
        guard function.takesTwo else { return try outer(function, u) * du }
        let (v, dv) = (arguments[1], try arguments[1].derivative(by: variable))
        switch function {
        case .min: return (du + dv - .call("sign", [u - v]) * (du - dv)) / .number(2)
        case .max: return (du + dv + .call("sign", [u - v]) * (du - dv)) / .number(2)
        case .mod where dv == .number(0): return du
        case .atan2: return (du * v - u * dv) / ((u ^ .number(2)) + (v ^ .number(2)))
        default: throw FormulaError.noDerivative(name)
        }
    }

    private static func outer(_ function: Function, _ u: FormulaNode) throws -> FormulaNode {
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
        case .abs: return call(.sign)
        case .sign, .floor, .ceil, .round: return .number(0)
        case .atan2, .min, .max, .mod: throw FormulaError.noDerivative(function.rawValue)
        }
    }
}

// Leaves out what adds nothing. It keeps second derivatives short, and `x^1` free of a power of zero.
private extension FormulaNode {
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
