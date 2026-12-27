/// How formulas are said. Only marks that cannot mean anything else outside of math are replaced everywhere.
enum SpokenMath {
    static let rules = menus + comparisons + functions + powers + symbols + operations

    /// "File > Export" and "File → Export" are steps, not math.
    private static let menus = [
        SpokenRule(#"(?<=[A-Za-z]{2})\s*(?:>|→|›|▸|»)\s*(?=[A-Z][a-z]|[A-Z]{2})"#, ", "),
    ]

    private static let comparisons = [
        SpokenRule(#"\s*(?:!==?|≠)\s*"#, " is not equal to "),
        SpokenRule(#"\s*(?:<=|≤|⩽)\s*(?=\S)"#, " is at most "),
        SpokenRule(#"\s*(?:>=|≥|⩾)\s*(?=\S)"#, " is at least "),
        SpokenRule(#"\s*(?:=>|⇒|⟹)\s*"#, " implies "),
        SpokenRule(#"\s*(?:⇔|⟺|↔)\s*"#, " if and only if "),
        SpokenRule(#"(?<=\bas [a-z])\s*(?:->|→|⟶)\s*"#, " goes to "),
        SpokenRule(#"\s*(?:->|→|⟶)\s*"#, " to "),
        SpokenRule(#"\s*===?\s*"#, " equals "),
        SpokenRule(#"\s*≈\s*"#, " is about "),
        SpokenRule(#"\s*(?:≡|≅)\s*"#, " is equivalent to "),
        SpokenRule(#"\s*:=\s*"#, " is defined as "),
        SpokenRule(#"\s*=\s*"#, " equals "),
        SpokenRule(#"\s*&&\s*"#, " and "),
        SpokenRule(#"\s*\|\|\s*"#, " or "),
        SpokenRule(#"\s+<\s+(?=\S)|(?<=\b\w)<(?=\w\b)"#, " is less than "),
        SpokenRule(#"\s+>\s+(?=\S)|(?<=\b\w)>(?=\w\b)"#, " is greater than "),
    ]

    private static let named = "sin|cos|tan|sec|csc|cot|sinh|cosh|tanh|arcsin|arccos|arctan|log|ln|exp|det|max|min|gcd|dim|ker|deg|tr|Var|E|Pr"

    private static let functions = [
        SpokenRule(#"(?<=\))\s?(?=[PE]\()"#, " times "),
        SpokenRule(#"\b([PE]r?)\(([^()|]*)\|([^()|]*)\)"#, "$1 of $2 given $3"),
        SpokenRule("(?<![A-Za-z])(\(named)|[A-Za-z]'{0,2})(⁻¹|\\^-1|\\^\\{-1\\})?\\(([^()]*)\\)", "$1$2 of $3", repeats: true),
        SpokenRule(#"\|([^|\s][^|]{0,12})\|"#, "the absolute value of $1"),
        SpokenRule(#"√\s*\(([^()]*)\)"#, "the square root of $1"),
        SpokenRule(#"√\s*"#, "the square root of "),
        SpokenRule(#"∛\s*"#, "the cube root of "),
        SpokenRule(#"\blog_?([₀-₉]|\d+)\s*"#, "log base $1 "),
        SpokenRule(#"\barc(sin|cos|tan)\b"#, "arc $1"),
        SpokenRule(#"\bsin\b"#, "sine"),
        SpokenRule(#"\bcos\b"#, "cosine"),
        SpokenRule(#"\btan\b(?=\sof\b|\s\w\b)"#, "tangent"),
        SpokenRule(#"\bln\b"#, "natural log"),
        SpokenRule(#"\bdet\b"#, "the determinant"),
        SpokenRule(#"\blim\b"#, "limit"),
        SpokenRule(#"\bd([a-z])\s?/\s?d([a-z])\b"#, "d $1 d $2"),
        SpokenRule(#"\bd([xyztuvrs])\b"#, "d $1"),
        SpokenRule(#"(?<![A-Za-z])([A-Za-z])''(?![A-Za-z])"#, "$1 double prime"),
        SpokenRule(#"(?<![A-Za-z'])([a-z])'(?=\sof\b)"#, "$1 prime"),
        SpokenRule(#"(?<![\w'])([a-z])!(?!\w)"#, "$1 factorial"),
        SpokenRule(#"\b(\d+)!(?=\s*[-+*/×·<>)]|\s+[a-z])"#, "$1 factorial"),
    ]

    private static let powers = [
        // 2a and 4ac are products. The voice would say the small word "a" there.
        SpokenRule(#"(\d)a\b"#, "$1 A"),
        SpokenRule(#"(\d)a([bcdxyz])\b"#, "$1 A $2"),
        SpokenRule(#"(\d)([bcxyz])([bcxyz])\b"#, "$1 $2 $3"),
        // mc² is two letters, not a word.
        SpokenRule(#"(?<![A-Za-z])([A-Za-z])([A-Za-z])(?=\^|[²³ⁿ⁴-⁹])"#, "$1 $2"),
        SpokenRule(#"\^\{([^{}]*)\}"#, "^($1)"),
        SpokenRule(#"\^\(?2\)?(?!\w|\.\d)|²"#, " squared "),
        SpokenRule(#"\^\(?3\)?(?!\w|\.\d)|³"#, " cubed "),
        SpokenRule(#"(?<=[A-Za-z])(?:⁻¹|\^\(?-1\)?)"#, " inverse"),
        SpokenRule(#"\^\(?-"#, " to the minus "),
        SpokenRule(#"⁻(?=[¹⁴-⁹⁰])"#, " to the minus "),
        SpokenRule(#"\^\(([^()]*)\)"#, " to the $1"),
        SpokenRule(#"\^"#, " to the "),
        SpokenRule("ⁿ", " to the n"),
    ] + zip("⁰¹⁴⁵⁶⁷⁸⁹", [0, 1, 4, 5, 6, 7, 8, 9]).map { SpokenRule("\($0)", " to the \($1)") }
        + "₀₁₂₃₄₅₆₇₈₉".enumerated().map { index, mark in SpokenRule("(?<!base )\(mark)", " sub \(index)") }
        + "₀₁₂₃₄₅₆₇₈₉".enumerated().map { index, mark in SpokenRule("\(mark)", "\(index)") }
        + [SpokenRule("ₙ", " sub n"), SpokenRule("ᵢ", " sub i"), SpokenRule(#"(?<![A-Za-z])([A-Za-z])_\{?(\w+)\}?"#, "$1 sub $2")]

    private static let symbols = ([
        "½": " and a half", "⅓": " and a third", "¼": " and a quarter", "¾": " and three quarters", "⅔": " and two thirds",
    ] as KeyValuePairs).map { SpokenRule("(?<=\\d)\\s?\($0)", $1) } + ([
        "½": "one half", "⅓": "one third", "¼": "one quarter", "¾": "three quarters", "⅔": "two thirds",
        "∞": "infinity", "∑": "the sum", "Σ": "the sum", "∏": "the product", "∫": "the integral of", "∂": "partial ", "∇": "the gradient of",
        "∈": "in", "∉": "not in", "⊂": "is a subset of", "⊆": "is a subset of", "∪": "union", "∩": "intersected with", "∅": "the empty set",
        "∀": "for all", "∃": "there is", "¬": "not ", "∧": "and", "∨": "or", "∘": "composed with", "⊥": "is perpendicular to",
        "∥": "is parallel to", "∝": "is proportional to", "±": "plus or minus ", "∴": "therefore", "ℝ": "R", "ℂ": "C", "ℤ": "Z", "ℕ": "N",
        "ℚ": "Q", "α": "alpha", "β": "beta", "γ": "gamma", "δ": "delta", "Δ": "delta ", "ε": "epsilon", "ϵ": "epsilon", "ζ": "zeta",
        "η": "eta", "θ": "theta", "κ": "kappa", "λ": "lambda", "μ": "mu", "ν": "nu", "ξ": "xi", "π": "pi", "ρ": "rho", "σ": "sigma",
        "τ": "tau", "φ": "phi", "ϕ": "phi", "χ": "chi", "ψ": "psi", "ω": "omega", "Ω": "omega", "Φ": "phi", "Ψ": "psi", "Γ": "gamma",
        "Λ": "lambda", "Θ": "theta",
    ] as KeyValuePairs).map { SpokenRule("(?<=\\d)(?=\($0))|(?<=\($0))(?=[A-Za-z])", " ").followed(by: SpokenRule($0, $1)) }.flatMap { $0 }

    /// A number, a variable or the end of a bracket. Dashes, slashes and stars between those are math.
    private static let operations = [
        SpokenRule(#"(?<=[\d)]|\b[A-Za-z]|\d[A-Za-z]|squared|cubed|pi|theta)\s{1,2}-\s(?=[\d(]|[A-Za-z]\b|the square root|pi\b)"#, " minus "),
        SpokenRule(#"(?<=\b[a-z])-(?=\d)"#, " minus "),
        SpokenRule(#"(?<=equals|to|of|is|than|plus|minus|times|over|most|least|and) (\(?)-(?=[\da-z√(])"#, " $1minus "),
        SpokenRule(#"^(\(?)-(?=[\da-z√(])"#, "$1minus "),
        SpokenRule(#"\s?\)\s?/\s?(?=[\w(])"#, "), all over "),
        SpokenRule(#"(?<=\w|\))\s{0,2}\+\s?(?=[\w(])"#, " plus "),
        SpokenRule(#"\s*÷\s*"#, " divided by "),
        SpokenRule(#"(?<=[\w)])\s?[×·⋅]\s?(?=[\w(])"#, " times "),
        SpokenRule(#"(?<=[\d)]|\b[A-Za-z])\s?\*\s?(?=[\d(]|[A-Za-z]\b)"#, " times "),
        SpokenRule(#"(?<=\)|\b[a-zA-Z]|squared|cubed)\s?/\s?(?=[\d(]|[A-Za-z]\b)|(?<=\d)\s?/\s?(?=\(|[a-zA-Z]\b)"#, " over "),
    ]
}

private extension SpokenRule {
    func followed(by next: SpokenRule) -> [SpokenRule] { [self, next] }
}
