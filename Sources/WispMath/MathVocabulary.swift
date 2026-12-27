import SwiftMath

/// Everything a formula may say. A command that is not here never reaches the typesetter.
enum MathVocabulary {
    /// How tightly a relation binds. Lines align at the loosest one.
    enum Relation: Int, Comparable {
        /// `\in`, arrows and colons, which often sit inside a statement.
        case weak
        /// `=`, `\cong`, `\le`, `\subseteq` and the like.
        case equal
        case implication

        static func < (a: Relation, b: Relation) -> Bool { a.rawValue < b.rawValue }
    }

    enum Kind: Equatable {
        case relation(Relation)
        case open, close, other
    }

    // MARK: Commands with arguments

    static let accents: Set<String> = [
        "hat", "tilde", "bar", "vec", "dot", "ddot", "check", "breve", "acute", "grave", "mathring", "widehat", "widetilde",
        "overrightarrow", "overleftarrow", "overleftrightarrow", "underrightarrow", "underleftarrow", "underleftrightarrow",
    ]
    static let oneArgument: Set<String> = accents.union([
        "overline", "underline", "overbrace", "underbrace", "boxed", "cancel", "bcancel", "xcancel", "phantom", "hphantom", "vphantom",
        "mathrel", "mathbin", "mathord", "mathop", "mathopen", "mathclose", "mathpunct", "mathinner", "bra", "ket",
    ])
    static let twoArguments: Set<String> = [
        "frac", "dfrac", "tfrac", "cfrac", "binom", "dbinom", "tbinom", "overset", "underset", "stackrel", "braket",
    ]
    static let fonts = [
        "mathrm": "mathrm", "mathbf": "mathbf", "mathit": "mathit", "mathsf": "mathsf", "mathtt": "mathtt", "mathcal": "mathcal",
        "mathscr": "mathcal", "mathfrak": "mathfrak", "mathbb": "mathbb", "mathds": "mathbb", "mathbbm": "mathbb",
        "boldsymbol": "boldsymbol", "bm": "boldsymbol", "pmb": "boldsymbol", "mathbfit": "boldsymbol", "mathnormal": "mathnormal",
    ]
    /// Old switches, which last to the end of their group.
    static let switches = [
        "bf": "mathbf", "rm": "mathrm", "it": "mathit", "sf": "mathsf", "tt": "mathtt", "cal": "mathcal", "frak": "mathfrak",
    ]
    static let texts = [
        "text": "text", "textrm": "text", "textnormal": "text", "textup": "text", "textsc": "text", "mbox": "text", "hbox": "text",
        "intertext": "text", "textbf": "textbf", "textit": "textit", "emph": "textit", "textsl": "textit", "textsf": "textsf", "texttt": "texttt",
    ]
    static let infix = ["over": "frac", "choose": "binom"]
    /// Arrows that grow with their labels, and the plain arrow that stands in for those the typesetter lacks.
    static let growingArrows: [String: String?] = [
        "xrightarrow": nil, "xleftarrow": nil, "xleftrightarrow": nil, "xRightarrow": nil, "xLeftarrow": nil, "xLeftrightarrow": nil,
        "xmapsto": nil, "xhookrightarrow": "hookrightarrow", "xhookleftarrow": "hookleftarrow", "xtwoheadrightarrow": "twoheadrightarrow",
        "xrightarrowtail": "rightarrowtail", "xlongequal": "=",
    ]

    // MARK: Commands that are left out, with the number of their arguments

    static let ignored = [
        "nonumber": 0, "notag": 0, "displaylimits": 0, "tiny": 0, "scriptsize": 0, "footnotesize": 0, "small": 0, "normalsize": 0,
        "large": 0, "Large": 0, "LARGE": 0, "huge": 0, "Huge": 0, "centering": 0, "noindent": 0, "relax": 0, "allowbreak": 0, "nobreak": 0,
        "strut": 0, "mathstrut": 0, "smash": 0, "tag": 1, "label": 1, "color": 1, "textcolor": 1, "colorbox": 1, "vspace": 1,
    ]

    // MARK: Environments

    static let matrices: Set<String> = ["matrix", "pmatrix", "bmatrix", "Bmatrix", "vmatrix", "Vmatrix", "smallmatrix"]
    static let environments = matrices.union([
        "array", "cases", "dcases", "rcases", "aligned", "align", "split", "gather", "gathered", "eqnarray", "equation", "alignedat",
        "alignat", "multline",
    ])
    static let starred: Set<String> = ["operatorname", "mathop", "tag", "hspace", "vspace"]

    // MARK: Delimiters

    /// As the typesetter reads them after `\left`, or nil.
    static func delimiter(_ token: LaTeXToken) -> String? {
        switch token {
        case let .character(character):
            if let named = unicodeDelimiters[character] { return named }
            return "()[]<>/|.".contains(character) ? String(character) : nil
        case let .command(name):
            if name == "|" { return #"\|"# }
            if name == "{" || name == "}" { return "\\" + name }
            return name.count > 1 && MTMathAtomFactory.delimiters[name] != nil ? "\\" + name : nil
        default: return nil
        }
    }

    private static let unicodeDelimiters: [Character: String] = [
        "⟨": #"\langle"#, "⟩": #"\rangle"#, "‖": #"\|"#, "∣": "|", "⌊": #"\lfloor"#, "⌋": #"\rfloor"#, "⌈": #"\lceil"#, "⌉": #"\rceil"#,
    ]

    static let sizes: Set<String> = Set(MTMathListBuilder.delimiterSizeCommands.keys)

    // MARK: Symbols

    static func isKnown(_ command: String) -> Bool {
        MTMathAtomFactory.atom(forLatexSymbol: command) != nil || ["lt", "gt", "lbrack", "rbrack"].contains(command)
    }

    static func isLargeOperator(_ symbol: String) -> Bool {
        symbol.hasPrefix("\\") && MTMathAtomFactory.atom(forLatexSymbol: String(symbol.dropFirst()))?.type == .largeOperator
    }

    /// The character of a sum, integral or the like. Nil for a name such as `\lim`.
    static func largeSymbol(_ name: String) -> String? {
        guard let atom = MTMathAtomFactory.atom(forLatexSymbol: name), atom.type == .largeOperator, atom.nucleus.count == 1 else { return nil }
        return atom.nucleus
    }

    static func canNegate(_ name: String) -> Bool { MTMathListBuilder.notCombinations[name] != nil }

    /// What a symbol does in a line: `node` is written as in the tree, with its backslash.
    static func kind(of symbol: String) -> Kind {
        guard symbol.hasPrefix("\\") else { return symbol.first.map { kind(of: $0) } ?? .other }
        let name = String(symbol.dropFirst())
        if let sized = sizedDelimiter(name) { return kind(of: sized) }
        if name.hasPrefix("not ") { return .relation(.equal) }
        if implications.contains(name) { return .relation(.implication) }
        if weak.contains(name) || growingArrows[name] != nil { return .relation(.weak) }
        if let extra = MathSymbols.table[name] { return extra.isRelation ? .relation(extra.isArrow ? .weak : .equal) : .other }
        switch name {
        case "{", "langle", "lfloor", "lceil", "lbrace": return .open
        case "}", "rangle", "rfloor", "rceil", "rbrace": return .close
        default: return MTMathAtomFactory.atom(forLatexSymbol: name)?.type == .relation || ["lt", "gt"].contains(name) ? .relation(.equal) : .other
        }
    }

    private static func kind(of character: Character) -> Kind {
        switch character {
        case "(", "[": return .open
        case ")", "]": return .close
        case "=", "<", ">": return .relation(.equal)
        case ":": return .relation(.weak)
        case _ where character.isASCII: return .other
        default:
            guard let name = names[String(character)] else { return .other }
            return kind(of: "\\" + name)
        }
    }

    /// SwiftMath builds this on first use without protection, so it is read once, while nothing else runs in SwiftMath.
    private static let names = MathInk.exclusively { MTMathAtomFactory.textToLatexSymbolName }

    private static func sizedDelimiter(_ name: String) -> String? {
        let command = String(name.prefix { $0.isLetter })
        guard sizes.contains(command), command.count < name.count else { return nil }
        return String(name.dropFirst(command.count))
    }

    private static let implications: Set<String> = [
        "implies", "impliedby", "iff", "Rightarrow", "Leftarrow", "Leftrightarrow", "Longrightarrow", "Longleftarrow", "Longleftrightarrow",
        "therefore", "because",
    ]
    private static let weak: Set<String> = [
        "in", "ni", "notin", "to", "rightarrow", "leftarrow", "longrightarrow", "longleftarrow", "leftrightarrow", "longleftrightarrow",
        "mapsto", "longmapsto", "hookrightarrow", "hookleftarrow", "twoheadrightarrow", "rightarrowtail", "mid", "nmid", "parallel", "perp",
        "vdash", "models", "gets", "uparrow", "downarrow", "nearrow", "searrow", "nwarrow", "swarrow", "bowtie",
    ]
}
