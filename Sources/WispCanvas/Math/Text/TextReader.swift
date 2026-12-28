import Foundation
import WispMath

/// Reads `@text` and `@code`, each with an optional number and one string.
///
/// These strings are whole sentences and lines of programs, so this forgives more than the readers of labels do: the string goes from the
/// first quotation mark to the last one, and a mark between them may stand there without a backslash. A backslash at the end of a line of
/// code stays, because a shell command goes on after it.
enum TextReader {
    static func isText(_ name: String) -> Bool { name == "@text" || name == "@code" }
    static func reads(_ line: String) -> Bool { line.split(maxSplits: 1, whereSeparator: \.isWhitespace).first.map { isText(String($0)) } ?? false }

    /// Nil when the line has no string that ends.
    static func command(in line: String) -> MathCommand? {
        let scalars = line.unicodeScalars
        guard let open = scalars.firstIndex(of: "\""), let close = scalars.lastIndex(of: "\""), open < close else { return nil }
        let words = line[..<open].split(whereSeparator: \.isWhitespace)
        let number = words.count == 2 ? Int(words[1]).flatMap { (1 ... TextLimits.highestNumber).contains($0) ? $0 : nil } : nil
        guard words.count == 1 || number != nil, scalars[scalars.index(after: close)...].allSatisfy(\.properties.isWhitespace) else { return nil }
        let raw = scalars[scalars.index(after: open) ..< close]
        if words[0] == "@code" { return .text([TextLine(.code, code(raw))], number: number) }
        // The last quotation mark had a backslash, so it is one of the text, and the end of the line never came.
        guard raw.reversed().prefix(while: { $0 == "\\" }).count.isMultiple(of: 2) else { return nil }
        let text = plainLines(raw).joined(separator: "\n")
        guard !text.isEmpty else { return .text([], number: number) }
        let lines = number == nil ? lines(of: text) : [TextLine(reading: text)]
        return .text(lines.map { TextLine($0.kind, cut($0.text)) }, number: number)
    }

    // MARK: - Code

    private static let tab = "    "

    private static func code(_ raw: Substring.UnicodeScalarView) -> String {
        let kept = unescaped(raw).unicodeScalars.filter { !LiteralText.isReordering($0) && ($0 == "\t" || $0.properties.generalCategory != .control) }
        let line = String(String.UnicodeScalarView(kept)).replacing("\t", with: tab)
        return cut(String(line.reversed().drop(while: \.isWhitespace).reversed()))
    }

    // MARK: - Words

    /// `\n` is a line break, but not in a formula, where it begins `\nabla`, nor in code.
    private static func plainLines(_ raw: Substring.UnicodeScalarView) -> [String] {
        let text = StyledText.mapWords(of: unescaped(raw)) { $0.replacing("\\n", with: "\n") }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { LiteralText.clean(String($0)).trimmingCharacters(in: .whitespaces) }
        return Array(lines.drop(while: \.isEmpty).reversed().drop(while: \.isEmpty).reversed())
    }

    /// Lines with a break between them stay one paragraph, such as an address. But a whole list in one string is a list, and an empty line
    /// ends a paragraph.
    private static func lines(of text: String) -> [TextLine] { text.components(separatedBy: "\n\n").flatMap(linesOfPart) }

    private static func linesOfPart(_ text: String) -> [TextLine] {
        text.split(separator: "\n").map { TextLine(reading: String($0)) }.reduce(into: []) { lines, line in
            guard line.kind == .paragraph, let last = lines.last, last.kind != .heading else { return lines.append(line) }
            lines[lines.count - 1] = TextLine(last.kind, last.text + "\n" + line.text)
        }
    }

    /// A quotation mark with one backslash is a quotation mark. With more, half of them are part of the text, as in every language that Claude
    /// writes: `\\\"` and `\\"` both stand for `\"`. All other backslashes stay as they are.
    private static func unescaped(_ raw: Substring.UnicodeScalarView) -> String {
        var (text, slashes) = (String.UnicodeScalarView(), 0)
        for scalar in raw {
            if scalar == "\\" { slashes += 1; continue }
            text.append(contentsOf: repeatElement("\\", count: scalar == "\"" ? slashes / 2 : slashes))
            text.append(scalar)
            slashes = 0
        }
        text.append(contentsOf: repeatElement("\\", count: slashes))
        return String(text)
    }

    private static func cut(_ text: String) -> String {
        text.count > TextLimits.lineLength ? text.prefix(TextLimits.lineLength - 1) + "…" : text
    }
}

extension TextLine {
    /// The draw line that `TextReader` reads as this one.
    func drawLine(number: Int) -> String {
        guard kind != .code else { return "@code \(number) \"\(Self.escaped(text))\"" }
        let text = written.contains("\n") ? StyledText.mapWords(of: written) { $0.replacing("\n", with: "\\n") } : written
        return "@text \(number) \"\(Self.escaped(text))\""
    }

    /// Backslashes in front of a quotation mark are doubled, and one more stands for the mark itself.
    private static func escaped(_ text: String) -> String {
        var (written, slashes) = (String.UnicodeScalarView(), 0)
        for scalar in text.unicodeScalars {
            if scalar == "\"" { written.append(contentsOf: repeatElement("\\", count: slashes + 1)) }
            slashes = scalar == "\\" ? slashes + 1 : 0
            written.append(scalar)
        }
        return String(written)
    }
}
