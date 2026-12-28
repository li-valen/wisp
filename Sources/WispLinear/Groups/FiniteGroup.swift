import Foundation

/// A small group, with every element as a rearrangement of a few places: numbers around a clock, the corners of a polygon, or just numbers.
struct FiniteGroup: Hashable, Sendable {
    enum Kind: Hashable, Sendable { case cyclic(Int), dihedral(Int), symmetric(Int), alternating(Int) }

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
        }
    }

    /// `z12`, `d4`, `s3` or `a4`. Nil for every other word, and for what has too many elements to show.
    init?(_ word: String) {
        guard let count = Int(word.dropFirst()), word.dropFirst().allSatisfy(\.isNumber) else { return nil }
        switch (word.first, count) {
        case ("z", 2 ... 24): self.init(.cyclic(count))
        case ("d", 3 ... 6): self.init(.dihedral(count))
        case ("s", 3 ... 4): self.init(.symmetric(count))
        case ("a", 3 ... 4): self.init(.alternating(count))
        default: return nil
        }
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
        }
    }

    /// A word for one element: `4` on a clock, `r2s` for a polygon, `(1,2)(3,4)` for the others.
    func element(_ word: String) -> Permutation? {
        switch kind {
        case let .cyclic(count): return Int(word).flatMap { (0 ..< count).contains($0) ? elements[$0] : nil }
        case .dihedral:
            let plain = word.filter { $0 != "^" }
            return elements.first { name($0).filter { $0 != "^" } == plain }
        case let .symmetric(count), let .alternating(count):
            guard let product = CycleWord(word)?.product, product.images.count <= count else { return nil }
            let element = Permutation(product.images + (product.images.count ..< count))
            return elements.contains(element) ? element : nil
        }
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

/// A group, and maybe one of its subgroups, in one word: `d4`, `z12/4`, `s4/(1,2),(3,4)`, `s\d4`.
///
/// `G/H` cuts the group into the cosets gH, and `H\G` into the cosets Hg.
struct GroupWord: Hashable, Sendable {
    struct Coset: Hashable, Sendable {
        /// What the subgroup was multiplied by.
        let leader: Permutation
        /// In the order of the subgroup.
        let elements: [Permutation]
    }

    let group: FiniteGroup
    let subgroup: [Permutation]?
    let isRight: Bool
    let cosets: [Coset]
    private let colors: [Permutation: Int]

    init?(_ word: String) {
        let isRight = word.contains("\\")
        let parts = word.split(separator: isRight ? "\\" : "/", omittingEmptySubsequences: false).map(String.init)
        guard (1 ... 2).contains(parts.count), let group = FiniteGroup(isRight ? parts[1] : parts[0]) else { return nil }
        (self.group, self.isRight) = (group, isRight)
        guard parts.count == 2 else {
            (subgroup, cosets, colors) = (nil, [], [:])
            return
        }
        guard let subgroup = Self.subgroup(isRight ? parts[0] : parts[1], in: group) else { return nil }
        self.subgroup = subgroup
        let left = Self.cosets(of: subgroup, in: group, isRight: false)
        cosets = isRight ? Self.cosets(of: subgroup, in: group, isRight: true) : left
        colors = Dictionary(uniqueKeysWithValues: left.enumerated().flatMap { index, coset in coset.elements.map { ($0, index) } })
    }

    /// The number of the left coset that it is in. The right ones show the same colors, which makes a normal subgroup easy to see.
    func color(_ element: Permutation) -> Int { colors[element] ?? 0 }

    private static func cosets(of subgroup: [Permutation], in group: FiniteGroup, isRight: Bool) -> [Coset] {
        group.elements.reduce(into: [Coset]()) { cosets, leader in
            guard !cosets.contains(where: { $0.elements.contains(leader) }) else { return }
            cosets.append(Coset(leader: leader, elements: subgroup.map { isRight ? $0.after(leader) : leader.after($0) }))
        }
    }

    /// From what makes it, with commas between, or from a name such as `a4` and `v4`.
    private static func subgroup(_ word: String, in group: FiniteGroup) -> [Permutation]? {
        if let named = named(word, in: group) { return named }
        let words = split(word)
        let generators = words.compactMap(group.element)
        return generators.isEmpty || generators.count < words.count ? nil : group.subgroup(generators)
    }

    private static func named(_ word: String, in group: FiniteGroup) -> [Permutation]? {
        let count: Int
        switch group.kind {
        case let .symmetric(all), let .alternating(all): count = all
        case .cyclic, .dihedral: return nil
        }
        if word == "v4", count == 4 { return group.subgroup(["(1,2)(3,4)", "(1,3)(2,4)"].compactMap(group.element)) }
        guard let small = FiniteGroup(word), let size = small.identity.images.count as Int?, size <= count, word.first == "s" || word.first == "a" else { return nil }
        let inside = Set(small.elements.map { Permutation($0.images + (size ..< count)) })
        let found = group.elements.filter(inside.contains)
        return found.count == inside.count ? found : nil
    }

    /// At the commas that stand outside of all brackets.
    private static func split(_ word: String) -> [String] {
        var (parts, depth) = ([""], 0)
        for letter in word {
            depth += letter == "(" ? 1 : letter == ")" ? -1 : 0
            if letter == ",", depth == 0 { parts.append("") } else { parts[parts.count - 1].append(letter) }
        }
        return parts
    }
}
