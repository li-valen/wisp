/// A way to rearrange the numbers from 0 on. Others see them from 1 on.
struct Permutation: Hashable, Sendable {
    /// Where each number goes.
    let images: [Int]

    init(_ images: [Int]) { self.images = images }

    static func identity(_ count: Int) -> Permutation { Permutation(Array(0 ..< count)) }

    init(cycle: [Int], count: Int) {
        let next = Dictionary(uniqueKeysWithValues: zip(cycle, cycle.dropFirst() + cycle.prefix(1)))
        images = (0 ..< count).map { next[$0] ?? $0 }
    }

    /// This one after another one.
    func after(_ first: Permutation) -> Permutation { Permutation(first.images.map { images[$0] }) }

    var inverse: Permutation { Permutation(images.indices.map { images.firstIndex(of: $0) ?? $0 }) }

    /// Those with more than one number, each from its smallest one on.
    var cycles: [[Int]] {
        images.indices.reduce(into: [[Int]]()) { cycles, start in
            guard images[start] != start, !cycles.contains(where: { $0.contains(start) }) else { return }
            var cycle = [start]
            while let last = cycle.last, images[last] != start { cycle.append(images[last]) }
            cycles.append(cycle)
        }
    }

    var isEven: Bool { cycles.reduce(0) { $0 + $1.count - 1 }.isMultiple(of: 2) }

    /// "(1 2 3)(4 5)", or "e" when nothing moves.
    var name: String {
        let text = cycles.map { "(" + $0.map { String($0 + 1) }.joined(separator: " ") + ")" }.joined()
        return text.isEmpty ? "e" : text
    }
}

/// A product of cycles in one word: `(1,2,3)(4,5)`, or `(123)(45)`.
struct CycleWord: Hashable, Sendable {
    static let most = 9
    private static let mostSteps = 5

    let factors: [Permutation]

    /// Nil for every other word.
    init?(_ word: String) {
        guard word.first == "(", word.last == ")" else { return nil }
        let cycles = word.dropFirst().dropLast().components(separatedBy: ")(").map(Self.cycle)
        guard cycles.allSatisfy({ $0 != nil }), let count = cycles.compactMap({ $0?.max() }).max(), count > 0 else { return nil }
        factors = cycles.compactMap { $0 }.map { Permutation(cycle: $0, count: count + 1) }
    }

    /// Nil unless it holds different numbers from 1 to 9.
    private static func cycle(_ text: String) -> [Int]? {
        let parts = text.contains(",") ? text.components(separatedBy: ",") : text.map(String.init)
        let numbers = parts.compactMap { Int($0) }.filter { (1 ... most).contains($0) }
        guard !numbers.isEmpty, numbers.count == parts.count, Set(numbers).count == numbers.count else { return nil }
        return numbers.map { $0 - 1 }
    }

    var count: Int { factors[0].images.count }
    /// The last factor is done first.
    var product: Permutation { factors.reduce(.identity(count)) { $0.after($1) } }

    /// What is done one after the other. Cycles that share no number are one step, and so is a product that is too long to follow.
    var steps: [Permutation] {
        let moved = factors.flatMap { $0.cycles.flatMap { $0 } }
        guard Set(moved).count < moved.count, factors.count <= Self.mostSteps else { return [product] }
        return factors.reversed()
    }
}
