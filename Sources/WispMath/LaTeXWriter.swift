/// Writes a tree as LaTeX that SwiftMath sets well. What SwiftMath lacks is written with what it has; lines in arrays and
/// `\middle` are only approximated here, because the composer draws them wherever it can reach.
struct LaTeXWriter {
    /// Width, ascent and descent in em. Needed for phantoms, which are left out without it.
    var measure: ((String) -> (width: Double, ascent: Double, descent: Double)?)?

    /// Draws nothing, and is spaced like a letter.
    static let nothing = #"\rule{0em}{0em}"#

    func write(_ nodes: [LaTeXNode]) -> String { nodes.map(write).joined() }

    private func write(_ node: LaTeXNode) -> String {
        switch node {
        case .mark: return ""
        case let .symbol(symbol): return write(symbol: symbol)
        case let .group(nodes): return nodes.isEmpty ? Self.nothing : "{\(write(nodes))}"
        case let .command(name, option, arguments): return write(name, option, arguments)
        case let .text(command, words): return Self.write(words: words, command)
        case let .scripts(base, sub, sup):
            return (base.map(write) ?? Self.nothing) + (sub.map { "_{\(write($0))}" } ?? "") + (sup.map { "^{\(write($0))}" } ?? "")
        case let .fence(fence): return write(fence)
        case let .table(table): return write(table)
        }
    }

    private func write(symbol: String) -> String {
        guard symbol.hasPrefix("\\") else { return symbol }
        let name = String(symbol.dropFirst())
        if name.hasPrefix("not "), let negated = MathSymbols.negated[name.dropFirst(4).filter(\.isLetter)] { return #"\mathrel{\#(negated)}"# }
        guard let extra = MathSymbols.table[name] else { return symbol + (symbol.hasSuffix("}") ? "" : " ") }
        // As words, because some of these characters are other commands to the typesetter.
        return extra.atomClass == "mathord" ? #"\text{\#(extra.character)}"# : #"\\#(extra.atomClass){\#(extra.character)}"#
    }

    private func write(_ name: String, _ option: [LaTeXNode]?, _ arguments: [[LaTeXNode]]) -> String {
        let written = arguments.map(write)
        switch name {
        case "operatorname" where arguments[0].count == 1: return #"\mathrm{\#(written[0])}"#
        case "phantom", "hphantom", "vphantom": return phantom(name, written[0])
        default: break
        }
        if let plain = MathVocabulary.growingArrows[name], let plain {
            let arrow = plain.count == 1 ? #"\mathrel{=}"# : "\\" + plain + " "
            let above = #"\overset{\#(written[0])}{\#(arrow)}"#
            return option.map { #"\underset{\#(write($0))}{\#(above)}"# } ?? above
        }
        return "\\" + name + (option.map { "[\(write($0))]" } ?? "") + written.map { "{\($0)}" }.joined()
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
        let rows = table.rows.map { $0.map(write).joined(separator: "&") }.joined(separator: #"\\ "#)
        guard table.name != "substack" else { return #"\substack{\#(rows)}"# }
        let name = Self.environment(for: table)
        return #"\begin{\#(name)}\#(rows)\end{\#(name)}"#
    }

    /// The typesetter refuses some environments when they have more columns than usual.
    private static func environment(for table: LaTeXTable) -> String {
        let columns = table.columnCount
        switch table.name {
        case "array": return "matrix"
        case "equation", "gather", "gathered", "multline": return columns == 1 ? "gather" : "aligned"
        case "align", "alignat", "alignedat", "split": return "aligned"
        case "eqnarray": return columns == 3 ? "eqnarray" : "aligned"
        case "cases", "dcases", "rcases": return columns <= 2 ? table.name : "matrix"
        default: return table.name
        }
    }
}
