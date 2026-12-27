/// A formula as LaTeX to paste into a problem set. It needs nothing but amsmath and amssymb.
///
///     PaperLaTeX(#"\Hom(V,W)=0"#)?.formula        // "\operatorname{Hom}(V, W) = 0"
///
/// It is written from the tree that the typesetter reads, not from the text that came in. So it is balanced, and what the
/// typesetter would leave out is left out here too.
public struct PaperLaTeX: Equatable, Sendable {
    /// All of it, without alignment. Fits between dollar signs.
    public let formula: String
    /// What comes before the relation at which a board aligns the line. Empty when the line starts with it or has none.
    public let lead: String
    /// The line from that relation on, or "" when it has none.
    public let tail: String
    /// Whether it starts with a relation, and so carries on the line above.
    public let continues: Bool

    /// Nil when the LaTeX cannot be read, or has a sign that these packages cannot make.
    public init?(_ latex: String) {
        guard let nodes = try? LaTeXParser.parse(latex) else { return nil }
        let main = MathRelations.main(in: nodes)
        func write(_ part: ArraySlice<LaTeXNode>) throws -> String { try PaperWriter().write(part.filter { $0 != .mark }) }
        // Both failures mean the same to the caller, who names the line.
        guard let formula = try? write(nodes[...]), let lead = try? write(nodes[..<(main ?? 0)]),
              let tail = try? write(main.map { nodes[$0...] } ?? []) else { return nil }
        (self.formula, self.lead, self.tail) = (formula, lead, tail)
        continues = Self.startsWithRelation(nodes)
    }

    /// The same as `continues`, for LaTeX that cannot be read. An unknown command at the start counts, since it could be a
    /// relation.
    public static func seemsToContinue(_ latex: String) -> Bool {
        let start = LaTeXLexer.tokens(in: latex).first { $0 != .space && $0 != .column }
        switch start {
        case nil: return true
        case let .command(name)?:
            let isStructure = ["begin", "left", "mleft"].contains(name) || MathVocabulary.twoArguments.contains(name)
                || MathVocabulary.oneArgument.contains(name) || MathVocabulary.fonts[name] != nil || MathVocabulary.texts[name] != nil
            let isNamed = isStructure || MathSymbols.operators[name] != nil || MathSymbols.table[name] != nil || MathVocabulary.isKnown(name)
            return !isNamed || isRelation(.symbol("\\" + (MathSymbols.aliases[name] ?? name)))
        case let .character(character)?: return isRelation(.symbol(MathSymbols.characters[character] ?? String(character)))
        case .space?, .open?, .close?, .sup?, .sub?, .column?, .row?: return false
        }
    }

    /// A label with formulas between dollar signs, as what goes inside `\text{...}`. Nil when one of the formulas cannot be
    /// written.
    public static func words(_ label: String) -> String? {
        try? MathText.runs(in: label).map { run in
            switch run {
            case let .text(words): return try PaperWords.escaped(words)
            case let .math(latex):
                guard let paper = PaperLaTeX(latex) else { throw LaTeXError("a formula among words") }
                return "$\(paper.formula)$"
            }
        }.joined()
    }

    /// What of a formula is missing in its LaTeX, or looks different there. Whoever copies it has to say so.
    public static func losses(in latex: String) -> [PaperLoss] {
        let tokens = LaTeXLexer.tokens(in: latex)
        return PaperLoss.allCases.filter { loss in tokens.indices.contains { loss.isAt($0, in: tokens) } }
    }

    /// The same for a label with formulas between dollar signs.
    public static func losses(inLabel label: String) -> [PaperLoss] {
        let found = MathText.runs(in: label).flatMap { run -> [PaperLoss] in if case let .math(latex) = run { losses(in: latex) } else { [] } }
        return PaperLoss.allCases.filter { found.contains($0) }
    }

    private static func startsWithRelation(_ nodes: [LaTeXNode]) -> Bool {
        nodes.first { $0 != .mark && !PaperWriter.isSpace($0) }.map(isRelation) ?? false
    }

    private static func isRelation(_ node: LaTeXNode) -> Bool {
        if case .relation = MathRelations.kind(of: node) { return true }
        return false
    }
}

/// What needs another package than amsmath and amssymb, or no formula can hold.
public enum PaperLoss: CaseIterable, Sendable {
    /// The strokes through a canceled term.
    case strokes
    /// The number beside an equation.
    case numbers
    case colors
    /// Script letters and a 1 with a double stroke, which are set in another style.
    case letters

    fileprivate func isAt(_ index: Int, in tokens: [LaTeXToken]) -> Bool {
        guard case let .command(name) = tokens[index] else { return tokens[index] == .character("𝟙") && self == .letters }
        switch self {
        case .strokes: return ["cancel", "bcancel", "xcancel"].contains(name)
        case .numbers: return ["tag", "tag*"].contains(name)
        case .colors: return ["color", "textcolor", "colorbox"].contains(name)
        case .letters:
            guard MathVocabulary.fonts[name] == "mathbb" else { return MathVocabulary.fonts[name] == "mathscr" }
            // Of the letters with a double stroke, amssymb has the capitals and the k.
            guard case let .character(letter)? = tokens[(index + 1)...].first(where: { $0 != .open && $0 != .space }) else { return false }
            return !letter.isUppercase && letter != "k"
        }
    }
}

/// Words for `\text{...}`.
enum PaperWords {
    private static let escapes: [Character: String] = [
        "{": #"\{"#, "}": #"\}"#, "#": "\\#", "%": #"\%"#, "&": #"\&"#, "_": #"\_"#, "$": #"\$"#,
        // These need math: in LaTeX's usual text font they are other characters.
        "\\": #"$\backslash$"#, "<": "$<$", ">": "$>$", "|": "$|$", "^": #"\^{}"#, "~": #"\~{}"#,
        "“": "``", "”": "''", "‘": "`", "’": "'", "–": "--", "—": "---", "…": #"\dots{}"#, "\u{A0}": "~",
    ]

    /// Letters stay as they are, in any language. A sign gets the command for it, as math.
    static func escaped(_ words: String) throws -> String {
        var (written, isOpen) = ("", false)
        for character in words {
            if character == "\"" {
                isOpen.toggle()
                written += isOpen ? "``" : "''"
            } else if let escape = escapes[character] {
                written += escape
            } else if character.isASCII || (character.isLetter && PaperSigns.character(character) == nil) {
                written.append(character)
            } else {
                written += "$\(try PaperWriter().write([.symbol(String(character))]))$"
            }
        }
        return written
    }
}
