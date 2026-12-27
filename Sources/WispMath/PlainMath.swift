import SwiftMath

/// A formula as ordinary text: what the board shows when LaTeX is broken, and what VoiceOver reads. Takes any input.
enum PlainMath {
    static let maxLength = 400

    static func text(_ source: String) -> String { read(source, isStyled: false) }

    /// The same for the eye, with variables as slanted letters of the math alphabet.
    static func styled(_ source: String) -> String { read(source, isStyled: true) }

    private static func read(_ source: String, isStyled: Bool) -> String {
        var reader = PlainReader(tokens: flattened(LaTeXLexer.tokens(in: source)).prefix(1_500), isStyled: isStyled)
        let text = reader.sequence(depth: 0)
        // No blank at the ends, nor before something that closes.
        let tidy = text.reduce(into: "") { line, character in
            if ")]},;".contains(character) { while line.last == " " { line.removeLast() } }
            if character != " " || !line.isEmpty { line.append(character) }
        }
        return String(tidy.prefix(maxLength).trimmingSuffix { $0 == " " })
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

private struct PlainReader {
    private static let maxDepth = 30
    var tokens: ArraySlice<LaTeXToken>
    let isStyled: Bool
    /// Inside words, where letters are no variables and spaces count.
    private var isInWords = false

    init(tokens: ArraySlice<LaTeXToken>, isStyled: Bool) { (self.tokens, self.isStyled) = (tokens, isStyled) }

    /// Up to a closing brace, which is taken.
    mutating func sequence(depth: Int) -> String {
        var line = PlainLineOfMath()
        while let token = tokens.popFirst() {
            if token == .close {
                if depth == 0 { continue }
                return line.text
            }
            let isScript = token == .sup || token == .sub
            line.append(piece(token, depth: depth), isInWords ? .other : isScript ? nil : kind(of: token))
        }
        return line.text
    }

    private func kind(of token: LaTeXToken) -> PlainLineOfMath.Kind {
        switch token {
        case let .character(character): return character.isLetter ? .variable : .other
        case let .command(name): return MathSymbols.operators[name] != nil || PlainSigns.isName(name) ? .name : PlainSigns.isLetter(name) ? .variable : .other
        default: return .other
        }
    }

    private mutating func argument(depth: Int) -> String {
        while tokens.first == .space { _ = tokens.popFirst() }
        guard let token = tokens.first, token != .close else { return "" }
        _ = tokens.popFirst()
        return depth > Self.maxDepth ? "" : token == .open ? sequence(depth: depth + 1) : piece(token, depth: depth + 1)
    }

    private mutating func words(depth: Int) -> String {
        let wasInWords = isInWords
        isInWords = true
        defer { isInWords = wasInWords }
        return argument(depth: depth)
    }

    private mutating func piece(_ token: LaTeXToken, depth: Int) -> String {
        switch token {
        case .space, .column: return " "
        case .row: return "; "
        case .close, .character("$"): return ""
        case .open: return depth > Self.maxDepth ? "" : sequence(depth: depth + 1)
        case .sup: return PlainSigns.script(argument(depth: depth), isRaised: true)
        case .sub: return PlainSigns.script(argument(depth: depth), isRaised: false)
        case .character("'"): return "′"
        case .character("-") where !isInWords: return "\u{2212}"
        case let .character(character): return letter(character)
        case let .command(name): return command(name, depth: depth)
        }
    }

    private func letter(_ character: Character) -> String { isStyled && !isInWords ? PlainSigns.slanted(character) : String(character) }

    private mutating func command(_ name: String, depth: Int) -> String {
        let name = MathSymbols.aliases[name] ?? name
        switch name {
        case "": return ""
        case "frac", "dfrac", "tfrac", "cfrac":
            let (above, below) = (argument(depth: depth), argument(depth: depth))
            // Without its lower half, a stroke would promise a division that is not there.
            return below.isEmpty ? above : PlainSigns.wrapped(above) + "/" + PlainSigns.wrapped(below)
        case "binom", "dbinom", "tbinom": return "(\(argument(depth: depth)) choose \(argument(depth: depth)))"
        case "sqrt": return "√" + PlainSigns.wrapped(argument(depth: depth))
        case "overset", "underset", "stackrel":
            _ = argument(depth: depth)
            return argument(depth: depth)
        case "mathbb": return words(depth: depth).map(PlainSigns.blackboard).joined()
        case "begin": return table(depth: depth)
        case "end":
            _ = argument(depth: depth)
            return ""
        case "left", "right", "middle", "limits", "nolimits": return delimiter()
        case ",", ":", ";", ">", "quad", "qquad", " ": return " "
        case "!": return ""
        default: return other(name, depth: depth)
        }
    }

    private mutating func other(_ name: String, depth: Int) -> String {
        if let count = MathVocabulary.ignored[name] {
            for _ in 0 ..< count { _ = argument(depth: depth) }
            return ""
        }
        if MathVocabulary.texts[name] != nil || name == "mathrm" || name.hasPrefix("operatorname") { return words(depth: depth) }
        if MathVocabulary.fonts[name] != nil { return argument(depth: depth) }
        if let mark = PlainSigns.accents[name] { return PlainSigns.accented(argument(depth: depth), mark) }
        if MathVocabulary.oneArgument.contains(name) { return argument(depth: depth) }
        return PlainSigns.symbol(name).map { $0.count == 1 ? $0.map(letter).joined() : $0 } ?? unknown(name, depth: depth)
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
        let name = words(depth: depth)
        if name == "array" || name.hasPrefix("alignat") { _ = argument(depth: depth) }
        var line = PlainLineOfMath()
        while let token = tokens.popFirst() {
            if token == .command("end") {
                _ = argument(depth: depth)
                break
            }
            if token == .row || token == .column { line.trim() }
            line.append(token == .column ? ", " : depth > Self.maxDepth ? "" : piece(token, depth: depth + 1), kind(of: token))
        }
        let inside = line.text.trimmingSuffix { $0 == " " || $0 == ";" }
        return name.contains("matrix") || name == "array" ? "[\(inside)]" : name.contains("cases") ? "{\(inside)}" : String(inside)
    }
}

/// Puts the pieces of a line together with the spaces that math has, and not those of the source.
private struct PlainLineOfMath {
    enum Kind { case variable, name, other }

    private(set) var text = ""
    private var last = Kind.other
    /// Whether the source had a blank after the last piece.
    private var hasBlank = false

    /// `kind` is nil for something that belongs to the piece before it, such as an exponent.
    mutating func append(_ piece: String, _ kind: Kind?) {
        guard piece != " " else { return hasBlank = true }
        guard !piece.isEmpty else { return }
        let next = kind ?? last
        // "ab" is a product, and "ker T" needs its blank even where the source has none.
        let isJoined = kind == nil || (last == .variable && next == .variable)
        let isApart = last != .other && next != .other && !isJoined
        let isOpen = text.last.map { "([{⟨√ ".contains($0) } ?? true
        text += (!isOpen && !isJoined && (hasBlank || isApart) ? " " : "") + (isOpen ? String(piece.drop { $0 == " " }) : piece)
        (last, hasBlank) = (next, false)
    }

    mutating func trim() {
        text = String(text.trimmingSuffix { $0 == " " })
        hasBlank = false
    }
}

private extension StringProtocol where SubSequence == Substring {
    func trimmingSuffix(_ isExtra: (Character) -> Bool) -> Substring {
        var rest = self[...]
        while let last = rest.last, isExtra(last) { rest = rest.dropLast() }
        return rest
    }
}
