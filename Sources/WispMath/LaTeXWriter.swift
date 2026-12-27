/// Writes a tree as LaTeX that SwiftMath sets well. What SwiftMath lacks is written with what it has; lines in arrays and
/// `\middle` are only approximated here, because the composer draws them wherever it can reach.
struct LaTeXWriter {
    /// TeX's styles. Needed because SwiftMath misjudges the height of a large operator with scripts beside it, so that
    /// a sum below a fraction bar runs into the bar.
    enum Style { case display, text, script }

    var style = Style.display
    /// Width, ascent and descent in em. Needed for phantoms, which are left out without it.
    var measure: ((String) -> (width: Double, ascent: Double, descent: Double)?)?

    /// Goes before a superscript. The composer uses it to make up for the extra weight, which closes the gap to the letter.
    var scriptGap = ""

    /// Draws nothing, and is spaced like a letter.
    static let nothing = #"\rule{0em}{0em}"#

    func write(_ nodes: [LaTeXNode]) -> String {
        var writer = self
        return nodes.indices.map { index in
            let node = nodes[index]
            writer.style = Self.styles[node] ?? writer.style
            return (index > 0 ? writer.gap(between: nodes[index - 1], and: node) : "") + writer.write(node) + (Self.isArrowLimit(node) ? #"\,"# : "")
        }.joined()
    }

    /// Where the typesetter leaves too much space between two neighbors, or none at all.
    private func gap(between before: LaTeXNode, and node: LaTeXNode) -> String {
        if isInlineOperator(node), Self.takesGap(after: before) { return #"\,"# }
        // In "G/ker f" the slash belongs to both sides alike.
        if before == .symbol("/"), Self.isOperatorName(node) { return #"\!"# }
        // A sum and a tall bracket next to it would touch.
        let touches = (Self.isLargeSymbol(before) && Self.isSizedBracket(node)) || (Self.isSizedBracket(before) && Self.isLargeSymbol(node))
        return style == .display && touches ? #"\,"# : ""
    }

    private static func isOperatorName(_ node: LaTeXNode) -> Bool {
        switch node {
        case let .symbol(symbol): return MathVocabulary.isLargeOperator(symbol) && MathVocabulary.largeSymbol(String(symbol.dropFirst())) == nil
        case let .command(name, _, _): return name.hasPrefix("operatorname")
        case let .scripts(base?, _, _): return isOperatorName(base)
        default: return false
        }
    }

    /// A sum, a product or the like, with or without its limits.
    private static func isLargeSymbol(_ node: LaTeXNode) -> Bool {
        switch node {
        case let .symbol(symbol): return symbol.split(separator: "\\").first.map { MathVocabulary.largeSymbol(String($0)) != nil } ?? false
        case let .scripts(base?, _, _): return isLargeSymbol(base)
        default: return false
        }
    }

    /// An opening bracket such as `\Bigl(`.
    private static func isSizedBracket(_ node: LaTeXNode) -> Bool {
        guard case let .symbol(symbol) = node, symbol.hasPrefix("\\") else { return false }
        let size = String(symbol.dropFirst().prefix { $0.isLetter })
        return size.count < symbol.count - 1 && size.hasSuffix("l") && MathVocabulary.sizes.contains(size)
    }

    private func write(_ nodes: [LaTeXNode], in style: Style) -> String {
        var writer = self
        writer.style = style
        return writer.write(nodes)
    }

    private static let styles: [LaTeXNode: Style] = [
        .symbol(#"\displaystyle"#): .display, .symbol(#"\textstyle"#): .text,
        .symbol(#"\scriptstyle"#): .script, .symbol(#"\scriptscriptstyle"#): .script,
    ]

    /// `\varinjlim`, which is an operator to people and an accent to the typesetter.
    private static func isArrowLimit(_ node: LaTeXNode) -> Bool {
        switch node {
        case let .scripts(base?, _, _): return isArrowLimit(base)
        case let .command(name, _, _): return name == "varinjlim" || name == "varprojlim"
        default: return false
        }
    }

    private func write(_ node: LaTeXNode) -> String {
        switch node {
        case .mark: return ""
        case let .symbol(symbol): return inlineOperator(symbol, scripts: "") ?? write(symbol: symbol)
        case let .group(nodes): return nodes.isEmpty ? Self.nothing : "{\(write(nodes))}"
        case let .command(name, option, arguments): return write(name, option, arguments)
        case let .text(command, words): return Self.write(words: words, command)
        case let .scripts(base, sub, sup):
            let scripts = (sub.map { "_{\(write($0, in: .script))}" } ?? "") + (sup.map { "^{\(Self.isLetter(base) ? scriptGap : "")\(write($0, in: .script))}" } ?? "")
            if case let .symbol(symbol)? = base, let inline = inlineOperator(symbol, scripts: scripts) { return inline }
            return (base.map(write) ?? Self.nothing) + scripts
        case let .fence(fence): return write(fence)
        case let .table(table): return write(table)
        }
    }

    /// Whether a superscript goes beside this, and not above it.
    private static func isLetter(_ base: LaTeXNode?) -> Bool {
        switch base {
        case let .symbol(symbol): return !MathVocabulary.isLargeOperator(symbol.split(separator: "\\").first.map { "\\" + $0 } ?? "")
        case let .command(name, _, _): return MathVocabulary.fonts[name] != nil || MathVocabulary.accents.contains(name)
        case .group, .fence: return true
        default: return false
        }
    }

    // MARK: Symbols

    /// A sum in text style, at the size of a sum in text. SwiftMath takes the large one there too, so this is written as a
    /// word of one character.
    private func inlineOperator(_ symbol: String, scripts: String) -> String? {
        let name = symbol.split(separator: "\\", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        guard style == .text, let character = MathVocabulary.largeSymbol(name) else { return nil }
        return #"\text{\#(character)}\#(scripts)\,"#
    }

    /// Whether this is a sum or the like, which is written as a letter here and so loses the space before it.
    private func isInlineOperator(_ node: LaTeXNode) -> Bool {
        switch node {
        case let .symbol(symbol): return inlineOperator(symbol, scripts: "") != nil
        case let .scripts(base?, _, _): return isInlineOperator(base)
        default: return false
        }
    }

    private static func takesGap(after node: LaTeXNode) -> Bool {
        if case let .symbol(symbol) = node, symbol.hasPrefix("\\"), symbol.dropFirst().first?.isLetter != true { return false }
        return [.other, .close].contains(MathRelations.kind(of: node)) && node != .symbol("+") && node != .symbol("-") && node != .mark
    }

    private func write(symbol: String) -> String {
        guard symbol.hasPrefix("\\") else { return symbol }
        let name = String(symbol.dropFirst())
        if name.hasPrefix("not "), let negated = MathSymbols.negated[name.dropFirst(4).filter(\.isLetter)] { return #"\mathrel{\#(negated)}"# }
        // Sized brackets are spaced like a fraction unless they say what they are.
        let size = String(name.prefix { $0.isLetter })
        if size.count < name.count, MathVocabulary.sizes.contains(size) {
            let side = size.hasSuffix("l") ? "mathopen" : size.hasSuffix("r") ? "mathclose" : size.hasSuffix("m") ? "mathrel" : "mathord"
            return "\\\(side){\(symbol) }"
        }
        if let sign = Self.signs[name] { return sign }
        guard let extra = MathSymbols.table[name] else { return symbol + (symbol.hasSuffix("}") ? "" : " ") }
        // As words, because some of these characters are other commands to the typesetter.
        return extra.atomClass == "mathord" ? #"\text{\#(extra.character)}"# : #"\\#(extra.atomClass){\#(extra.character)}"#
    }

    private static let signs = [
        // Punctuation, as in LaTeX: close to the name of the map, with a clear space after it.
        "colon": #"\rule{0.11em}{0em}\mathord{:}\rule{0.33em}{0em}"#,
        // The bar of the font is heavier than the letters around it. This is as thick as any other rule.
        "mid": #"\mathrel{\rule{0.04em}{0em}\rule[-0.2em]{0.042em}{0.92em}\rule{0.08em}{0em}}"#,
    ]

    // MARK: Commands

    private func write(_ name: String, _ option: [LaTeXNode]?, _ arguments: [[LaTeXNode]]) -> String {
        let written = zip(arguments, Self.styles(of: name, in: style)).map { write($0, in: $1) }
        switch name {
        case "operatorname" where arguments[0].count == 1: return #"\mathrm{\#(written[0])}"#
        case "phantom", "hphantom", "vphantom": return phantom(name, written[0])
        // Small like any fraction in text. SwiftMath keeps the letters of this one large.
        case "tfrac": return #"{\textstyle \frac{\#(written[0])}{\#(written[1])}}"#
        // A little taller than its content, or the stroke through an x would hide in the x.
        case "cancel", "bcancel", "xcancel": return #"\\#(name){\rule[-0.14em]{0em}{0.92em}\#(written[0])}"#
        // Smaller than SwiftMath makes it, and with a little air, so that it stands over the hook and not on the stroke.
        case "sqrt" where option != nil:
            return #"\sqrt[\scriptscriptstyle \#(write(option ?? [], in: .script))\;]{\#(written[0])}"#
        case "varinjlim": return #"\underrightarrow{\mathrm{lim}}"#
        case "varprojlim": return #"\underleftarrow{\mathrm{lim}}"#
        // The font names the glyphs of wide accents in its own way. Its plain ones grow just as well.
        case "widehat": return #"\hat{\#(written[0])}"#
        case "widetilde": return #"\tilde{\#(written[0])}"#
        case "mathscr": return #"\mathcal{\#(written[0])}"#
        case "vec": return #"\overset{\scriptscriptstyle \rightarrow }{\#(written[0])}"#
        case "overrightarrow", "overleftarrow", "overleftrightarrow":
            return #"\overset{\long\#(name.dropFirst(4)) }{\#(written[0])}"#
        default: break
        }
        if let plain = MathVocabulary.growingArrows[name], let plain {
            let arrow = plain.count == 1 ? #"\mathrel{=}"# : "\\" + plain + " "
            let above = #"\overset{\#(written[0])}{\#(arrow)}"#
            return option.map { #"\underset{\#(write($0, in: .script))}{\#(above)}"# } ?? above
        }
        return "\\" + name + (option.map { "[\(write($0, in: .script))]" } ?? "") + written.map { "{\($0)}" }.joined()
    }

    /// The styles of two arguments. Unused ones are ignored.
    private static func styles(of name: String, in style: Style) -> [Style] {
        switch name {
        case "frac", "binom": return Array(repeating: style == .display ? .text : .script, count: 2)
        case "dfrac", "dbinom": return [.display, .display]
        case "tfrac": return [.script, .script]
        case "tbinom", "cfrac": return [.text, .text]
        case "overset", "underset", "stackrel": return [.script, style]
        case _ where MathVocabulary.growingArrows.keys.contains(name): return [.script, .script]
        default: return [style, style]
        }
    }

    private func phantom(_ name: String, _ content: String) -> String {
        guard let size = measure?(content) else { return "" }
        func em(_ value: Double) -> String { "\((value * 1000).rounded() / 1000)em" }
        let wide = "\\rule{\(em(size.width))}{0em}"
        let tall = "\\rule[\(em(-size.descent))]{0em}{\(em(size.ascent + size.descent))}"
        return (name == "vphantom" ? "" : wide) + (name == "hphantom" ? "" : tall)
    }

    // MARK: Words

    /// Marks and signs are written as letters, or they would be spaced like operators.
    static func write(words: String, _ command: String) -> String {
        "\\" + command + "{" + words.map { character -> String in
            switch character {
            case "-": return "\u{2010}"
            case "'": return "’"
            case ",", ";", ":", "!", "?", "(", ")", "[", "]", "=", "+", "<", ">", "*": return #"\mathord{\#(character)}"#
            case "{", "}", "#", "%", "&", "_", "$": return "\\\(character)"
            case "\\", "^", "~": return " "
            default: return String(character)
            }
        }.joined() + "}"
    }

    // MARK: Fences and tables

    private func write(_ fence: LaTeXFence) -> String {
        func spaced(_ delimiter: String) -> String { delimiter.last?.isLetter == true ? delimiter + " " : delimiter }
        let middles = fence.middles.map { #"\;\#($0 == "." ? "" : spaced($0))\;"# } + [""]
        let inside = zip(fence.parts, middles).map { write($0) + $1 }.joined()
        return #"\left\#(spaced(fence.left))\#(inside.isEmpty ? Self.nothing : inside)\right\#(spaced(fence.right))"#
    }

    private func write(_ table: LaTeXTable) -> String {
        // `\substack` sets its lines flush left. A small matrix of them is centered.
        let start = table.name == "substack" ? #"\scriptstyle "# : ""
        let name = Self.environment(for: table)
        let cell: Style = ["substack", "smallmatrix"].contains(table.name) ? .script : name.contains("matrix") || name == "cases" || name == "rcases" ? .text : style
        let rows = table.rows.map { $0.map { start + write($0, in: cell) }.joined(separator: "&") }.joined(separator: #"\\ "#)
        return #"\begin{\#(name)}\#(rows)\end{\#(name)}"#
    }

    /// The typesetter refuses some environments when they have more columns than usual.
    private static func environment(for table: LaTeXTable) -> String {
        let columns = table.columnCount
        switch table.name {
        case "array", "substack": return "matrix"
        case "equation", "gather", "gathered", "multline": return columns == 1 ? "gather" : "aligned"
        case "align", "alignat", "alignedat", "split": return "aligned"
        case "eqnarray": return columns == 3 ? "eqnarray" : "aligned"
        case "cases", "dcases", "rcases": return columns <= 2 ? table.name : "matrix"
        default: return table.name
        }
    }
}
