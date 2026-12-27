import SwiftMath

/// A formula as ordinary text: what the board shows when LaTeX is broken, and what VoiceOver reads. Takes any input.
enum PlainMath {
    static let maxLength = 400

    static func text(_ source: String) -> String {
        var reader = Reader(tokens: flattened(LaTeXLexer.tokens(in: source)).prefix(1_500))
        let text = reader.sequence(depth: 0)
        let trimmed = text.drop { $0 == " " }.replacing(#/ +([)\]},;])/#) { $0.output.1 }
        return String(trimmed.reversed().drop { $0 == " " }.reversed().prefix(maxLength))
    }

    /// Braces around braces say nothing, and broken input can have thousands.
    private static func flattened(_ tokens: [LaTeXToken]) -> [LaTeXToken] {
        var (kept, run): ([LaTeXToken], Int) = ([], 0)
        for token in tokens {
            run = token == .open ? run + 1 : 0
            if run <= 8 { kept.append(token) }
        }
        return kept
    }
}

private struct Reader {
    private static let maxDepth = 30
    var tokens: ArraySlice<LaTeXToken>

    /// Up to a closing brace, which is taken.
    mutating func sequence(depth: Int) -> String {
        var text = ""
        while let token = tokens.popFirst() {
            if token == .close {
                if depth == 0 { continue }
                return text
            }
            append(piece(token, depth: depth), to: &text)
        }
        return text
    }

    private func append(_ piece: String, to text: inout String) {
        let isOpen = text.last.map { "([{⟨√ ".contains($0) } ?? true
        text += isOpen ? String(piece.drop { $0 == " " }) : piece
    }

    private mutating func argument(depth: Int) -> String {
        while tokens.first == .space { _ = tokens.popFirst() }
        guard let token = tokens.first, token != .close else { return "" }
        _ = tokens.popFirst()
        return depth > Self.maxDepth ? "" : token == .open ? sequence(depth: depth + 1) : piece(token, depth: depth + 1)
    }

    private mutating func piece(_ token: LaTeXToken, depth: Int) -> String {
        switch token {
        case .space, .column: return " "
        case .row: return "; "
        case .close, .character("$"): return ""
        case .open: return depth > Self.maxDepth ? "" : sequence(depth: depth + 1)
        case .sup: return Self.script(argument(depth: depth), Self.raised, "^")
        case .sub: return Self.script(argument(depth: depth), Self.lowered, "_")
        case .character("'"): return "′"
        case let .character(character): return String(character)
        case let .command(name): return command(name, depth: depth)
        }
    }

    private mutating func command(_ name: String, depth: Int) -> String {
        let name = MathSymbols.aliases[name] ?? name
        switch name {
        case "": return ""
        case "frac", "dfrac", "tfrac", "cfrac": return Self.wrapped(argument(depth: depth)) + "/" + Self.wrapped(argument(depth: depth))
        case "binom", "dbinom", "tbinom": return "(\(argument(depth: depth)) choose \(argument(depth: depth)))"
        case "sqrt": return "√" + Self.wrapped(argument(depth: depth))
        case "overset", "underset", "stackrel":
            _ = argument(depth: depth)
            return argument(depth: depth)
        case "mathbb": return argument(depth: depth).map(Self.blackboard).joined()
        case "begin": return table(depth: depth)
        case "end":
            _ = argument(depth: depth)
            return ""
        case "left", "right", "middle", "limits", "nolimits": return delimiter()
        case ",", ":", ";", ">", "quad", "qquad", " ": return " "
        case "!": return ""
        default: break
        }
        if let count = MathVocabulary.ignored[name] {
            for _ in 0..<count { _ = argument(depth: depth) }
            return ""
        }
        if MathVocabulary.texts[name] != nil || MathVocabulary.fonts[name] != nil || name.hasPrefix("operatorname") { return argument(depth: depth) }
        if let mark = Self.accents[name] { return Self.accented(argument(depth: depth), mark) }
        if MathVocabulary.oneArgument.contains(name) { return argument(depth: depth) }
        return Self.symbol(name) ?? unknown(name, depth: depth)
    }

    /// Reads like a function: `\foo{x}` becomes foo(x).
    private mutating func unknown(_ name: String, depth: Int) -> String {
        var text = name
        while tokens.first == .open { text += "(\(argument(depth: depth)))" }
        return text
    }

    /// "." stands for no delimiter.
    private mutating func delimiter() -> String {
        guard tokens.first == .character(".") else { return "" }
        _ = tokens.popFirst()
        return ""
    }

    private mutating func table(depth: Int) -> String {
        let name = argument(depth: depth)
        if name == "array" || name.hasPrefix("alignat") { _ = argument(depth: depth) }
        var text = ""
        while let token = tokens.popFirst() {
            if token == .command("end") {
                _ = argument(depth: depth)
                break
            }
            let isBreak = token == .row || token == .column
            if isBreak { text = String(text.reversed().drop { $0 == " " }.reversed()) }
            append(token == .column ? ", " : depth > Self.maxDepth ? "" : piece(token, depth: depth + 1), to: &text)
        }
        let inside = text.trimmingSuffix { $0 == " " || $0 == ";" }
        return name.contains("matrix") || name == "array" ? "[\(inside)]" : name.contains("cases") ? "{\(inside)}" : String(inside)
    }

    // MARK: Characters

    private static func symbol(_ name: String) -> String? {
        if let extra = MathSymbols.table[name] { return extra.character }
        if name == "xrightarrow" || name == "xhookrightarrow" || name == "xtwoheadrightarrow" { return "→" }
        if let atom = MTMathAtomFactory.atom(forLatexSymbol: name), !atom.nucleus.isEmpty { return atom.nucleus == "∗" ? "*" : atom.nucleus }
        if name == "langle" { return "⟨" }
        return MTMathAtomFactory.atom(forLatexSymbol: name) != nil ? "" : name.first?.isLetter == true ? nil : name
    }

    private static func wrapped(_ text: String) -> String {
        text.count > 1 && text.contains { " +-−=/,".contains($0) } ? "(\(text))" : text
    }

    private static func script(_ text: String, _ table: [Character: Character], _ sign: String) -> String {
        guard !text.isEmpty else { return "" }
        if ["*", "′", "′′"].contains(text) { return text }
        let small = text.compactMap { table[$0] }
        if small.count == text.count { return String(small) }
        return text.allSatisfy { $0.isLetter || $0.isNumber } ? sign + text : "\(sign)(\(text))"
    }

    private static let raised: [Character: Character] = [
        "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
    ]
    private static let lowered: [Character: Character] = [
        "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
    ]
    private static let accents = [
        "hat": "\u{302}", "widehat": "\u{302}", "bar": "\u{304}", "overline": "\u{304}", "tilde": "\u{303}", "widetilde": "\u{303}",
        "dot": "\u{307}", "vec": "\u{20D7}",
    ]

    private static func accented(_ text: String, _ mark: String) -> String { text.count == 1 ? text + mark : text }

    private static func blackboard(_ character: Character) -> String {
        let known: [Character: String] = ["C": "ℂ", "H": "ℍ", "N": "ℕ", "P": "ℙ", "Q": "ℚ", "R": "ℝ", "Z": "ℤ", "1": "𝟙"]
        if let letter = known[character] { return letter }
        guard let ascii = character.asciiValue, character.isUppercase, let scalar = Unicode.Scalar(0x1D538 + UInt32(ascii) - 65) else { return String(character) }
        return String(Character(scalar))
    }
}

private extension String {
    func trimmingSuffix(_ isExtra: (Character) -> Bool) -> Substring {
        var rest = Substring(self)
        while let last = rest.last, isExtra(last) { rest = rest.dropLast() }
        return rest
    }
}
