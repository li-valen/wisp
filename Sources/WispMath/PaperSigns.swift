import SwiftMath

/// What amsmath and amssymb call the signs that the typesetter knows by another name.
enum PaperSigns {
    // MARK: Commands

    /// Commands that plain LaTeX lacks, and what says the same there.
    private static let commands: [String: String] = [
        "coloneqq": ":=", "coloneq": ":=", "eqqcolon": "=:", "Colon": "::", "lt": "<", "gt": ">", "questeq": #"\overset{?}{=}"#,
        "nequiv": #"\not\equiv"#, "nsubset": #"\not\subset"#, "nsupset": #"\not\supset"#, "nni": #"\not\ni"#, "notni": #"\not\ni"#,
        "nsqsubseteq": #"\not\sqsubseteq"#, "nsqsupseteq": #"\not\sqsupseteq"#,
        "longhookrightarrow": #"\hookrightarrow"#, "longtwoheadrightarrow": #"\twoheadrightarrow"#, "longrightarrowtail": #"\rightarrowtail"#,
        "qed": #"\blacksquare"#, "QED": #"\blacksquare"#, "omicron": "o", "angstrom": #"\text{\AA}"#,
        "cc": #"\text{ç}"#, "CC": #"\text{Ç}"#, "iddots": risingDots, "adots": risingDots, "biconditional": #"\longleftrightarrow"#,
        "larr": #"\leftarrow"#, "rarr": #"\rightarrow"#, "lrarr": #"\leftrightarrow"#, "harr": #"\leftrightarrow"#,
        "Larr": #"\Leftarrow"#, "lArr": #"\Leftarrow"#, "Rarr": #"\Rightarrow"#, "rArr": #"\Rightarrow"#,
        "Lrarr": #"\Leftrightarrow"#, "lrArr": #"\Leftrightarrow"#, "Harr": #"\Leftrightarrow"#, "hArr": #"\Leftrightarrow"#,
        // It takes what follows as its argument in LaTeX.
        "mod": #"\mod{}"#,
    ]

    /// The only way to these dots without another package.
    private static let risingDots = #"\mathinner{\raise1pt\hbox{.}\,\raise4pt\hbox{.}\,\raise7pt\hbox{.}}"#

    /// Letters that LaTeX only has among words.
    private static let letters: Set<String> = ["AA", "AE", "O", "OE", "aa", "ae", "o", "oe", "ss"]

    private static let operators: Set<String> = [
        "arccot", "arcsec", "arccsc", "sech", "csch", "arcsinh", "arccosh", "arctanh", "arccoth", "arcsech", "arccsch",
    ]

    /// Signs that need another package. No command of these two is close enough to stand in for them.
    static let missing: Set<String> = [
        "oiint", "oiiint", "intclockwise", "intctrclockwise", "varointclockwise", "ointctrclockwise", "roundimplies",
        "twoheadrightarrowtail", "lbar", "llbracket", "rrbracket",
    ]

    /// Signs that LaTeX sets as superscripts.
    private static let raisedCommands: [String: [LaTeXNode]] = [
        "degree": [.symbol(#"\circ"#)], "doubleprime": [.symbol(#"\prime"#), .symbol(#"\prime"#)], "upquote": [.symbol(#"\prime"#)],
    ]

    static func command(_ name: String) throws -> String {
        guard !missing.contains(name) else { throw LaTeXError("no plain LaTeX for \(name)") }
        if letters.contains(name) { return #"\text{\\#(name)}"# }
        return commands[name] ?? (operators.contains(name) ? #"\operatorname{\#(name)}"# : "\\" + name)
    }

    // MARK: Negations

    private static let negations = [
        "=": "neq", "in": "notin", "mid": "nmid", "parallel": "nparallel", "cong": "ncong", "sim": "nsim", "subseteq": "nsubseteq",
        "supseteq": "nsupseteq", "le": "nleq", "leq": "nleq", "ge": "ngeq", "geq": "ngeq", "<": "nless", ">": "ngtr", "prec": "nprec",
        "succ": "nsucc", "trianglelefteq": "ntrianglelefteq", "trianglerighteq": "ntrianglerighteq", "triangleleft": "ntriangleleft",
        "triangleright": "ntriangleright", "to": "nrightarrow", "rightarrow": "nrightarrow", "Rightarrow": "nRightarrow",
        "implies": "nRightarrow", "iff": "nLeftrightarrow", "vdash": "nvdash", "models": "nvDash",
    ]

    /// `\not` through a sign, given as in the tree. LaTeX draws most of these badly, so its own sign is used where it has one.
    static func negated(_ symbol: String) throws -> String {
        let name = symbol.filter { $0 != "\\" && $0 != " " }
        if let known = negations[name] { return "\\" + known }
        return #"\not"# + (symbol.hasPrefix("\\") ? try command(name) : symbol)
    }

    // MARK: Characters

    /// Signs that the typesetter finds under another name, or not at all.
    private static let characters: [Character: String] = [
        "→": #"\to"#, "⊥": #"\perp"#, "ϵ": #"\epsilon"#, "ϕ": #"\phi"#, "ϑ": #"\vartheta"#, "ϱ": #"\varrho"#, "ϖ": #"\varpi"#,
        "∂": #"\partial"#, "•": #"\bullet"#, "≔": ":=", "≢": #"\not\equiv"#, "⊄": #"\not\subset"#, "⊅": #"\not\supset"#, "∌": #"\not\ni"#,
        "∷": "::", "∎": #"\blacksquare"#,
        "𝟙": #"\mathbf{1}"#, "ℂ": #"\mathbb{C}"#, "ℍ": #"\mathbb{H}"#, "ℕ": #"\mathbb{N}"#, "ℙ": #"\mathbb{P}"#, "ℚ": #"\mathbb{Q}"#,
        "ℝ": #"\mathbb{R}"#, "ℤ": #"\mathbb{Z}"#, "𝕜": #"\Bbbk"#,
    ]

    /// SwiftMath builds this on first use without protection, so it is read once, while nothing else runs in SwiftMath.
    private static let names = MathInk.exclusively { MTMathAtomFactory.textToLatexSymbolName }
    private static let doubleStruck: ClosedRange<UInt32> = 0x1D538 ... 0x1D551

    /// The command for a typed sign. Nil for a letter or a sign that has none.
    static func character(_ character: Character) -> String? {
        if let known = characters[character] { return known }
        if let known = MathSymbols.characters[character] { return known.hasPrefix("\\") ? try? command(String(known.dropFirst())) : known }
        guard !character.isASCII, let scalar = character.unicodeScalars.first, character.unicodeScalars.count == 1 else { return nil }
        if doubleStruck.contains(scalar.value), let letter = Unicode.Scalar(scalar.value - doubleStruck.lowerBound + 0x41) {
            return #"\mathbb{\#(letter)}"#
        }
        return names[String(character)].flatMap { try? command($0) }
    }

    // MARK: Small signs

    private static let small: [Character: (letter: String, isRaised: Bool)] = [
        "⁺": ("+", true), "⁻": ("-", true), "ⁿ": ("n", true), "ⁱ": ("i", true), "ᵀ": ("T", true), "₊": ("+", false), "₋": ("-", false),
        "ₙ": ("n", false), "ᵢ": ("i", false), "ⱼ": ("j", false), "ₖ": ("k", false), "ₘ": ("m", false),
    ]

    /// What a sign such as "²" or `\degree` says as a script, and whether that is a superscript.
    static func script(_ node: LaTeXNode) -> (nodes: [LaTeXNode], isRaised: Bool)? {
        guard case let .symbol(symbol) = node else { return nil }
        if symbol == "°" { return ([.symbol(#"\circ"#)], true) }
        if symbol.hasPrefix("\\") { return raisedCommands[String(symbol.dropFirst())].map { ($0, true) } }
        guard let character = symbol.first, symbol.count == 1 else { return nil }
        if let digit = PlainSigns.smallDigits[character] { return ([.symbol(String(digit.digit))], digit.isRaised) }
        return small[character].map { ([.symbol($0.letter)], $0.isRaised) }
    }
}

extension MathVocabulary {
    /// Whether a command joins two terms, as `\otimes` does.
    static func isBinary(_ name: String) -> Bool {
        MathSymbols.table[name].map { $0.atomClass == "mathbin" } ?? (MTMathAtomFactory.atom(forLatexSymbol: name)?.type == .binaryOperator)
    }
}
