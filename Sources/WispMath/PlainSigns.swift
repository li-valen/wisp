import SwiftMath

/// The characters that stand for commands where a formula is plain text.
enum PlainSigns {
    static func symbol(_ name: String) -> String? {
        if let extra = MathSymbols.table[name] { return extra.character }
        if name == "xrightarrow" || name == "xhookrightarrow" || name == "xtwoheadrightarrow" { return "→" }
        if let atom = MTMathAtomFactory.atom(forLatexSymbol: name), !atom.nucleus.isEmpty { return atom.nucleus == "∗" ? "*" : atom.nucleus }
        if name == "langle" { return "⟨" }
        return MTMathAtomFactory.atom(forLatexSymbol: name) != nil ? "" : name.first?.isLetter == true ? nil : name
    }

    /// Whether this is a word such as "ker", which needs a blank between itself and a letter.
    static func isName(_ command: String) -> Bool { MTMathAtomFactory.atom(forLatexSymbol: command).map { $0.type == .largeOperator && $0.nucleus.count > 1 } ?? false }

    static func isLetter(_ command: String) -> Bool { symbol(command).map { $0.count == 1 && $0.first?.isLetter == true } ?? false }

    static func wrapped(_ text: String) -> String {
        text.count > 1 && text.contains { " +-−=/,".contains($0) } ? "(\(text))" : text
    }

    static func script(_ text: String, isRaised: Bool) -> String {
        guard !text.isEmpty else { return "" }
        if ["*", "′", "′′"].contains(text) { return text }
        let small = text.compactMap { (isRaised ? raised : lowered)[$0] }
        if small.count == text.count { return String(small) }
        let sign = isRaised ? "^" : "_"
        return text.allSatisfy { $0.isLetter || $0.isNumber } ? sign + text : "\(sign)(\(text))"
    }

    private static let raised: [Character: Character] = [
        "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
    ]
    private static let lowered: [Character: Character] = [
        "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
    ]
    /// Which digit a small one stands for, and whether it is raised.
    static let smallDigits: [Character: (digit: Character, isRaised: Bool)] = raised.reduce(into: [:]) { $0[$1.value] = ($1.key, true) }
        .merging(lowered.map { ($0.value, ($0.key, false)) }) { first, _ in first }

    static let accents = [
        "hat": "\u{302}", "widehat": "\u{302}", "bar": "\u{304}", "overline": "\u{304}", "tilde": "\u{303}", "widetilde": "\u{303}",
        "dot": "\u{307}", "vec": "\u{20D7}",
    ]

    static func accented(_ text: String, _ mark: String) -> String { text.count == 1 ? text + mark : text }

    static func blackboard(_ character: Character) -> String {
        let known: [Character: String] = ["C": "ℂ", "H": "ℍ", "N": "ℕ", "P": "ℙ", "Q": "ℚ", "R": "ℝ", "Z": "ℤ", "1": "𝟙"]
        if let letter = known[character] { return letter }
        guard let ascii = character.asciiValue, character.isUppercase else { return String(character) }
        return moved(ascii, from: "A", to: 0x1D538) ?? String(character)
    }

    /// The letter as a variable, from the slanted alphabet that every math font has. Anything else stays as it is.
    static func slanted(_ character: Character) -> String {
        if character == "h" { return "ℎ" }
        if let other = slantedVariants[character] { return other }
        if let ascii = character.asciiValue, character.isLetter {
            return (character.isUppercase ? moved(ascii, from: "A", to: 0x1D434) : moved(ascii, from: "a", to: 0x1D44E)) ?? String(character)
        }
        guard let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1, (0x3B1 ... 0x3C9).contains(scalar.value) else {
            return String(character)
        }
        return Unicode.Scalar(0x1D6FC + scalar.value - 0x3B1).map { String(Character($0)) } ?? String(character)
    }

    private static let slantedVariants: [Character: String] = ["ϵ": "𝜖", "ϑ": "𝜗", "ϕ": "𝜙", "ϱ": "𝜚", "ϖ": "𝜛"]

    private static func moved(_ ascii: UInt8, from first: Unicode.Scalar, to start: UInt32) -> String? {
        Unicode.Scalar(start + UInt32(ascii) - first.value).map { String(Character($0)) }
    }
}
