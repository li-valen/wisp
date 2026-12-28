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
        let parts = Self.parts(word, at: isRight ? "\\" : "/")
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

    /// `z/6` and `z/6z` are ways to write `z6`.
    private static func parts(_ word: String, at mark: Character) -> [String] {
        let parts = word.split(separator: mark, omittingEmptySubsequences: false).map(String.init)
        guard mark == "/", parts.count > 1, parts[0] == "z" else { return parts }
        return ["z" + parts[1].filter(\.isNumber)] + parts.dropFirst(2)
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
        case .cyclic, .dihedral, .quaternion, .klein, .product: return nil
        }
        // Around a square with its corners numbered one after the other, and around a triangle and a pair.
        let turns = [("z2", "(1,2)"), ("z3", "(1,2,3)"), ("z4", "(1,2,3,4)"), ("d4", "(1,2,3,4) (1,3)"), ("d3", "(1,2,3) (1,2)")]
        if let (_, makers) = turns.first(where: { $0.0 == word.replacingOccurrences(of: "c", with: "z") }) {
            let generators = makers.split(separator: " ").compactMap { group.element(String($0)) }
            return generators.count == makers.split(separator: " ").count ? group.subgroup(generators) : nil
        }
        if ["v4", "k4"].contains(word), count == 4 { return group.subgroup(["(1,2)(3,4)", "(1,3)(2,4)"].compactMap(group.element)) }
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
