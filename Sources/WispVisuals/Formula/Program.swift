import Foundation

/// A formula made ready to be worked out many times: a short list of steps on a stack. It cannot do anything but arithmetic, its
/// length is limited, and it always ends.
public struct Program: Equatable, Sendable {
    enum Operation: Equatable, Sendable {
        case push(Double)
        /// A number on the board, by its place in `slots`.
        case slot(Int)
        /// x, y or t, the index of a sum, or what a function was called with.
        case local(Int)
        case store(Int)
        case add, subtract, multiply, divide, power, negate, factorial
        /// A power such as 2/3 with an odd number below the line: the real root, so there is one for negative numbers too.
        case root(top: Int, bottom: Int)
        case one(Function), two(Function)
        /// Takes the two ends from the stack, runs the steps after it for each whole number between them, and leaves the sum. `kept` is where a
        /// sum that only depends on its ends keeps itself, so that the next longer one only adds what is new.
        case sum(local: Int, length: Int, kept: Int?)
    }

    static let mostTerms = 1000

    /// How many steps one value may take in sums. A curve needs hundreds of values for one picture, and an equation thousands.
    enum Budget: Int, Sendable { case number = 120_000, curve = 8000, field = 1500 }

    let operations: [Operation]
    let localCount: Int
    let stackSize: Int
    let budget: Budget

    /// The value for x (or t) and y, with the numbers of the board as they are now. Not finite where there is none.
    public func value(at first: Double = 0, _ second: Double = 0, slots: [Double]) -> Double {
        withRunner(slots) { $0.value(first, second) }
    }

    /// The values for many x at once, without starting over for each.
    public func values(at places: [Double], slots: [Double]) -> [Double] {
        withRunner(slots) { runner in places.map { runner.value($0, 0) } }
    }

    /// Whether there is no value there because a sum in it is too long, and not because there is none.
    func isTooLong(at first: Double = 0, _ second: Double = 0, slots: [Double]) -> Bool {
        withRunner(slots) { runner in
            _ = runner.value(first, second)
            return runner.isExhausted
        }
    }

    private func withRunner<Result>(_ slots: [Double], _ work: (Runner) -> Result) -> Result {
        operations.withUnsafeBufferPointer { operations in
            slots.withUnsafeBufferPointer { slots in
                withUnsafeTemporaryAllocation(of: Double.self, capacity: localCount + stackSize + 1) { memory in
                    memory.initialize(repeating: 0)
                    return work(Runner(operations: operations, slots: slots, memory: memory, localCount: localCount, budget: Double(budget.rawValue)))
                }
            }
        }
    }
}

private struct Runner {
    let operations: UnsafeBufferPointer<Program.Operation>
    let slots: UnsafeBufferPointer<Double>
    /// The locals first, then the stack, and at the very end the steps that sums have taken.
    let memory: UnsafeMutableBufferPointer<Double>
    let localCount: Int
    let budget: Double

    private var steps: Int { memory.count - 1 }
    var isExhausted: Bool { memory[steps] > budget }

    func value(_ first: Double, _ second: Double) -> Double {
        if localCount > 0 { memory[0] = first }
        if localCount > 1 { memory[1] = second }
        memory[steps] = 0
        var top = localCount
        run(0 ..< operations.count, &top)
        return memory[top - 1]
    }

    private func run(_ range: Range<Int>, _ top: inout Int) {
        var index = range.lowerBound
        while index < range.upperBound {
            let operation = operations[index]
            index += 1
            switch operation {
            case let .push(value): push(value, &top)
            case let .slot(slot): push(slot < slots.count ? slots[slot] : .nan, &top)
            case let .local(local): push(memory[local], &top)
            case let .store(local):
                top -= 1
                memory[local] = memory[top]
            case .add: combine(&top) { $0 + $1 }
            case .subtract: combine(&top) { $0 - $1 }
            case .multiply: combine(&top) { $0 * $1 }
            case .divide: combine(&top) { $0 / $1 }
            case .power: combine(&top, Self.power)
            case .negate: memory[top - 1] = -memory[top - 1]
            case let .root(first, second): memory[top - 1] = Self.root(memory[top - 1], first, second)
            case .factorial: memory[top - 1] = Self.factorial(memory[top - 1])
            case let .one(function): memory[top - 1] = function.value(memory[top - 1])
            case let .two(function): combine(&top) { function.value($0, $1) }
            case let .sum(local, length, kept):
                addUp(local, index ..< index + length, kept, &top)
                index += length
            }
        }
    }

    private func push(_ value: Double, _ top: inout Int) {
        memory[top] = value
        top += 1
    }

    private func combine(_ top: inout Int, _ work: (Double, Double) -> Double) {
        top -= 1
        memory[top - 1] = work(memory[top - 1], memory[top])
    }

    /// More terms than allowed give no value at all. Leaving some out would be a wrong sum.
    private func addUp(_ local: Int, _ body: Range<Int>, _ kept: Int?, _ top: inout Int) {
        top -= 2
        let (from, to) = (memory[top].rounded(.up), memory[top + 1].rounded(.down))
        guard from.isFinite, to.isFinite else { return push(.nan, &top) }
        guard to - from < Double(Program.mostTerms) else {
            memory[steps] = .infinity
            return push(.nan, &top)
        }
        var (total, term) = (0.0, from)
        if let kept, memory[kept] == 1, memory[kept + 1] == from, memory[kept + 2] <= to { (total, term) = (memory[kept + 3], memory[kept + 2] + 1) }
        while term <= to {
            memory[steps] += Double(body.count)
            guard !isExhausted else { return push(.nan, &top) }
            memory[local] = term
            run(body, &top)
            top -= 1
            total += memory[top]
            term += 1
        }
        if let kept, to >= from { (memory[kept], memory[kept + 1], memory[kept + 2], memory[kept + 3]) = (1, from, to, total) }
        push(total, &top)
    }

    /// Squares and cubes are most of all powers, and `pow` is slow.
    private static func power(_ base: Double, _ exponent: Double) -> Double {
        if exponent == 2 { return base * base }
        return exponent == 3 ? base * base * base : pow(base, exponent)
    }

    /// The odd root has the sign of its number, and an even power of it has none.
    private static func root(_ base: Double, _ top: Int, _ bottom: Int) -> Double {
        let size = pow(abs(base), Double(top) / Double(bottom))
        return base < 0 && !top.isMultiple(of: 2) ? -size : size
    }

    private static func factorial(_ value: Double) -> Double {
        guard value >= 0, value == value.rounded() else { return .nan }
        // Larger than any number there is here. Under a line it makes nothing, which is what is missing from the sum.
        guard value <= 170 else { return .infinity }
        return value < 2 ? 1 : (2 ... Int(value)).reduce(1) { $0 * Double($1) }
    }
}

extension Function {
    func value(_ x: Double) -> Double {
        switch self {
        case .sin: return Foundation.sin(x)
        case .cos: return Foundation.cos(x)
        case .tan: return Foundation.tan(x)
        case .sec: return 1 / Foundation.cos(x)
        case .csc: return 1 / Foundation.sin(x)
        case .cot: return Foundation.cos(x) / Foundation.sin(x)
        case .asin: return Foundation.asin(x)
        case .acos: return Foundation.acos(x)
        case .atan: return Foundation.atan(x)
        case .sinh: return Foundation.sinh(x)
        case .cosh: return Foundation.cosh(x)
        case .tanh: return Foundation.tanh(x)
        case .exp: return Foundation.exp(x)
        case .ln: return x > 0 ? Foundation.log(x) : .nan
        case .log2: return x > 0 ? Foundation.log2(x) : .nan
        case .log10: return x > 0 ? Foundation.log10(x) : .nan
        case .sqrt: return x.squareRoot()
        case .cbrt: return Foundation.cbrt(x)
        case .abs: return Swift.abs(x)
        case .sign: return x > 0 ? 1 : x < 0 ? -1 : x
        case .floor: return x.rounded(.down)
        case .ceil: return x.rounded(.up)
        case .round: return x.rounded()
        case .atan2, .min, .max, .mod, .side, .agreed: return .nan
        }
    }

    /// `mod` has the sign of what it divides by, as in mathematics.
    func value(_ x: Double, _ y: Double) -> Double {
        switch self {
        case .atan2: return Foundation.atan2(x, y)
        case .min: return Swift.min(x, y)
        case .max: return Swift.max(x, y)
        case .mod: return x - y * (x / y).rounded(.down)
        case .side: return x == 0 ? Function.sign.value(y) : Function.sign.value(x)
        case .agreed: return x == y ? x : Swift.abs(x - y) <= 1e-9 * Swift.max(1, Swift.abs(x), Swift.abs(y)) ? (x + y) / 2 : .nan
        default: return .nan
        }
    }
}
