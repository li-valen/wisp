import Foundation

/// A small group, with every element as a rearrangement of a few places: numbers around a clock, the corners of a polygon, or just numbers.
struct FiniteGroup: Hashable, Sendable {
    enum Kind: Hashable, Sendable {
        case cyclic(Int), dihedral(Int), symmetric(Int), alternating(Int), quaternion, klein
        /// Pairs of numbers, each around a clock of its own.
        case product(Int, Int)
    }

    let kind: Kind
    /// The identity first, and then in the order in which people list them.
    let elements: [Permutation]

    var identity: Permutation { elements[0] }

    init(_ kind: Kind) {
        self.kind = kind
        switch kind {
        case let .cyclic(count): elements = (0 ..< count).map { Self.turn($0, count) }
        case let .dihedral(count): elements = (0 ..< count).map { Self.turn($0, count) } + (0 ..< count).map { Self.flip($0, count) }
        case let .symmetric(count): elements = Self.sorted(Self.arrangements(count))
        case let .alternating(count): elements = Self.sorted(Self.arrangements(count).filter(\.isEven))
        case .quaternion: elements = Quaternions.elements
        case .klein: elements = Self.pairs(2, 2)
        case let .product(first, second): elements = Self.pairs(first, second)
        }
    }

    /// Other names for the same groups.
    private static let families: [String: String] = ["c": "z", "dih": "d", "sym": "s", "alt": "a", "k": "v"]
    private static let mostPairs = 16

    /// `z12`, `d4`, `s3`, `a4`, `q8`, `v4` or `z2xz2`. Nil for every other word, and for what has too many elements to show.
    init?(_ word: String) {
        let factors = word.split(separator: "x", omittingEmptySubsequences: false).map { factor -> (family: String, count: Int?) in
            let family = String(factor.prefix(while: \.isLetter))
            return (Self.families[family] ?? family, Int(factor.dropFirst(family.count)))
        }
        guard let first = factors.first, let count = first.count, let last = factors.last?.count else { return nil }
        if factors.count == 2 {
            guard factors.allSatisfy({ $0.family == "z" }), count > 1, last > 1, count * last <= Self.mostPairs else { return nil }
            self.init(.product(count, last))
            return
        }
        guard factors.count == 1 else { return nil }
        switch (first.family, count) {
        case ("z", 2 ... 24): self.init(.cyclic(count))
        case ("d", 3 ... 6): self.init(.dihedral(count))
        case ("s", 3 ... 4): self.init(.symmetric(count))
        case ("a", 3 ... 4): self.init(.alternating(count))
        case ("q", 8): self.init(.quaternion)
        case ("v", 4): self.init(.klein)
        default: return nil
        }
    }

    /// The first clock and then the second one, side by side.
    private static func pairs(_ first: Int, _ second: Int) -> [Permutation] {
        (0 ..< first).flatMap { a in (0 ..< second).map { b in
            Permutation((0 ..< first).map { ($0 + a) % first } + (0 ..< second).map { ($0 + b) % second + first })
        } }
    }

    private static func turn(_ steps: Int, _ count: Int) -> Permutation { Permutation((0 ..< count).map { ($0 + steps) % count }) }
    /// First over the line through the first corner, then so many turns.
    private static func flip(_ steps: Int, _ count: Int) -> Permutation { Permutation((0 ..< count).map { (steps - $0 + count) % count }) }

    private static func arrangements(_ count: Int) -> [Permutation] {
        func rest(_ numbers: [Int]) -> [[Int]] {
            numbers.isEmpty ? [[]] : numbers.flatMap { first in rest(numbers.filter { $0 != first }).map { [first] + $0 } }
        }
        return rest(Array(0 ..< count)).map(Permutation.init)
    }

    /// By how much they move, and then by name.
    private static func sorted(_ elements: [Permutation]) -> [Permutation] {
        func key(_ element: Permutation) -> (Int, Int, String) {
            (element.images.enumerated().filter { $0.offset != $0.element }.count, element.cycles.count, element.name)
        }
        return elements.sorted { key($0) < key($1) }
    }

    // MARK: - Names

    /// As LaTeX for turns and flips, and as it is written by hand for the others.
    func name(_ element: Permutation) -> String {
        switch kind {
        case .cyclic: return String(element.images[0])
        case let .dihedral(count):
            let isFlip = element.images[1] != (element.images[0] + 1) % count
            let steps = element.images[0]
            let turn = steps == 0 ? "" : steps == 1 ? "r" : "r^\(steps)"
            return isFlip ? turn + "s" : turn.isEmpty ? "e" : turn
        case .symmetric, .alternating: return element.name
        case .quaternion: return Quaternions.names[element.images[0]]
        case .klein: return ["e", "a", "b", "c"][element.images[0] * 2 + element.images[2] - 2]
        case let .product(first, _): return "(\(element.images[0]),\(element.images[first] - first))"
        }
    }

    /// Whether its names are letters and numbers of math, and not the cycles of a permutation.
    var hasMathNames: Bool {
        switch kind {
        case .symmetric, .alternating: return false
        case .cyclic, .dihedral, .quaternion, .klein, .product: return true
        }
    }

    /// A word for one element: `4` on a clock, `r2s` for a polygon, `(1,2)(3,4)` for the others.
    func element(_ word: String) -> Permutation? {
        switch kind {
        case let .cyclic(count): return Int(word).flatMap { (0 ..< count).contains($0) ? elements[$0] : nil }
        case .dihedral: return product(of: word)
        case .quaternion, .klein, .product: return elements.first { name($0) == word }
        case let .symmetric(count), let .alternating(count):
            guard let product = CycleWord(word)?.product, product.images.count <= count else { return nil }
            let element = Permutation(product.images + (product.images.count ..< count))
            return elements.contains(element) ? element : nil
        }
    }

    /// Turns and flips written next to each other: `r2`, `r^3s`, and `sr`, which is the same flip as `r^3s` in a square. The last one is done first.
    private func product(of word: String) -> Permutation? {
        var (rest, result) = (word.filter { $0 != "^" }[...], identity)
        guard !rest.isEmpty else { return nil }
        while let letter = rest.popFirst() {
            let digits = rest.prefix(while: \.isNumber)
            rest = rest.dropFirst(digits.count)
            let power = digits.isEmpty ? 1 : Int(digits) ?? 1
            guard let next = letter == "r" ? elements[power % identity.images.count] : letter == "s" ? (power.isMultiple(of: 2) ? identity : elements[identity.images.count]) : letter == "e" ? identity : nil else { return nil }
            result = result.after(next)
        }
        return result
    }

    // MARK: - Inside of it

    /// Everything that these make, in the order of the group.
    func subgroup(_ generators: [Permutation]) -> [Permutation] {
        var known: Set<Permutation> = [identity]
        var new: [Permutation] = [identity]
        while !new.isEmpty {
            new = Array(Set(new.flatMap { element in generators.map { $0.after(element) } }).subtracting(known))
            known.formUnion(new)
        }
        return elements.filter(known.contains)
    }

    /// Elements that are the same thing seen from somewhere else.
    var classes: [[Permutation]] {
        elements.reduce(into: [[Permutation]]()) { classes, element in
            guard !classes.contains(where: { $0.contains(element) }) else { return }
            let same = Set(elements.map { $0.after(element).after($0.inverse) })
            classes.append(elements.filter(same.contains))
        }
    }
}
