/// The stamps that are whole pictures written in one word: `space:[…]`, `(1,2,3)(4,5)`, `d4/r2`. Everything else is the name of a small drawing.
public enum WrittenWord: Equatable, Sendable {
    case space, permutation, group

    private static let families: Set<String> = ["z", "c", "d", "s", "a", "q", "v", "k", "dih", "sym", "alt", "gl", "sl"]

    /// Nil for a word that is not meant as one of them. One that is can still be wrong, and then it is no drawing either.
    public init?(_ name: String) {
        if name.first == "(" {
            self = .permutation
        } else if name.hasPrefix("space"), name.contains(where: { ":([".contains($0) }) {
            self = .space
        } else if Self.isGroup(name) {
            self = .group
        } else {
            return nil
        }
    }

    /// `d4`, `z2xz2`, `s4/v4`, `s\d4` or `z/6`: a letter that groups are called by and a number, alone or in front of what it is divided by.
    private static func isGroup(_ name: String) -> Bool {
        let isRight = name.contains("\\")
        let parts = name.split(separator: isRight ? "\\" : "/", omittingEmptySubsequences: false).map(String.init)
        guard let whole = isRight ? parts.last : parts.first else { return false }
        if whole == "z", parts.count > 1 { return parts[1].first?.isNumber == true }
        return whole.split(separator: "x", omittingEmptySubsequences: false).allSatisfy { factor in
            let letters = factor.prefix(while: \.isLetter), digits = factor.dropFirst(letters.count)
            return families.contains(String(letters)) && !digits.isEmpty && digits.allSatisfy(\.isNumber)
        }
    }
}
