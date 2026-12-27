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

    private static func startsWithRelation(_ nodes: [LaTeXNode]) -> Bool {
        nodes.first { $0 != .mark && !PaperWriter.isSpace($0) }.map(isRelation) ?? false
    }

    private static func isRelation(_ node: LaTeXNode) -> Bool {
        if case .relation = MathRelations.kind(of: node) { return true }
        return false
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
