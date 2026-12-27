import Foundation

/// Turns simple LaTeX into text that a person can read, for plain labels and for VoiceOver. Never fails.
enum PlainLatex {
    static func readable(_ latex: String) -> String {
        var rest = Substring(latex.filter { $0 != "$" })
        let text = text(&rest, isGroup: false)
        let words = text.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        return words.replacingOccurrences(of: "⟨ ", with: "⟨").replacingOccurrences(of: " ⟩", with: "⟩")
    }

    /// Everything up to the end, or to the brace that closes a group.
    private static func text(_ rest: inout Substring, isGroup: Bool) -> String {
        var text = ""
        while let next = rest.first, !(isGroup && next == "}") { text += piece(&rest) }
        if isGroup { _ = rest.popFirst() }
        return text
    }

    /// One symbol, command or group.
    private static func piece(_ rest: inout Substring) -> String {
        guard let first = rest.popFirst() else { return "" }
        switch first {
        case "{": return text(&rest, isGroup: true)
        case "}": return ""
        case "'": return "′"
        case "^": return script(piece(&rest), upper, mark: "^")
        case "_": return script(piece(&rest), lower, mark: "_")
        case "\\": return command(&rest)
        default: return String(first)
        }
    }

    private static func command(_ rest: inout Substring) -> String {
        let name = rest.prefix { $0.isASCII && $0.isLetter }
        // A line break and the spacing commands are a space. Anything else, such as a brace, stands for itself.
        guard !name.isEmpty else { return rest.popFirst().map { "\\,;:!".contains($0) ? " " : String($0) } ?? "" }
        rest = rest[name.endIndex...].drop { $0 == " " }
        if let accent = accents[String(name)] { return piece(&rest) + accent }
        if name == "mathbb" { return String(piece(&rest).map { doubled[$0] ?? $0 }) }
        if fonts.contains(String(name)) { return piece(&rest) }
        if let symbol = symbols[String(name)] { return spaced.contains(symbol) ? " \(symbol) " : symbol }
        // The space ended the name, and a word such as "ker" needs it back before a letter.
        return String(name) + (rest.first.map { $0.isLetter || $0 == "\\" } ?? false ? " " : "")
    }

    /// Small raised or lowered characters where they exist, or the mark that was written.
    private static func script(_ text: String, _ table: [Character: Character], mark: String) -> String {
        if mark == "^", ["*", "′", "⊥", "†"].contains(text) { return text }
        let small = text.compactMap { table[$0] }
        return small.count == text.count ? String(small) : mark + text
    }

    private static let fonts: Set<String> = ["text", "mathrm", "mathbf", "mathcal", "mathfrak", "operatorname", "frac", "left", "right"]
    private static let accents = ["bar": "\u{304}", "overline": "\u{304}", "hat": "\u{302}", "tilde": "\u{303}", "widetilde": "\u{303}"]
    private static let doubled: [Character: Character] = ["C": "ℂ", "F": "𝔽", "N": "ℕ", "Q": "ℚ", "R": "ℝ", "Z": "ℤ"]
    private static let spaced: Set<String> = ["⊗", "⊕", "×", "∘", "→", "=", "≅", "≤", "≥"]
    private static let upper = table("0123456789+-=()ni", "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁼⁽⁾ⁿⁱ")
    private static let lower = table("0123456789+-=()aeijkmnoprstx", "₀₁₂₃₄₅₆₇₈₉₊₋₌₍₎ₐₑᵢⱼₖₘₙₒₚᵣₛₜₓ")

    private static func table(_ from: String, _ to: String) -> [Character: Character] {
        Dictionary(uniqueKeysWithValues: zip(from, to))
    }

    private static let symbols = [
        "alpha": "α", "beta": "β", "gamma": "γ", "delta": "δ", "epsilon": "ε", "varepsilon": "ε", "eta": "η", "theta": "θ",
        "iota": "ι", "kappa": "κ", "lambda": "λ", "mu": "μ", "nu": "ν", "pi": "π", "rho": "ρ", "sigma": "σ", "tau": "τ",
        "phi": "φ", "varphi": "φ", "chi": "χ", "psi": "ψ", "omega": "ω", "Gamma": "Γ", "Delta": "Δ", "Lambda": "Λ", "Pi": "Π",
        "Sigma": "Σ", "Phi": "Φ", "Psi": "Ψ", "Omega": "Ω", "partial": "∂", "otimes": "⊗", "oplus": "⊕", "times": "×",
        "circ": "∘", "to": "→", "cong": "≅", "leq": "≤", "geq": "≥", "langle": "⟨", "rangle": "⟩", "perp": "⊥", "infty": "∞",
        "wedge": "∧", "exists": "∃", "forall": "∀", "in": "∈", "subset": "⊂", "prime": "′", "bullet": "•", "ast": "*",
        "quad": " ", "dagger": "†",
    ]
}
