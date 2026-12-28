/// A string of `@text` or `@code` that Claude wrote over several lines, most likely a letter.
///
/// A draw line ends with its line, and the rest of the letter would be read aloud. So each part becomes a line that is whole: every line of
/// code gets its own `@code`, a blank line or a list begins another `@text`, and any other line break becomes `\n`. The string goes on until
/// a line ends with a quotation mark or begins with a command. One that never ends is written down all the same.
struct StringOverLines {
    private enum Place: Equatable {
        /// The start of a line, which may become `@text 3 "`.
        case head(String)
        /// In a line that is none of these.
        case elsewhere
        case string
        /// After a line break in the string, with what there is of the next line.
        case between(breaks: Int, start: String)
    }

    private static let longestHead = 12

    private var place = Place.head("")
    private var isCode = false, isNumbered = false
    /// Whether it went over a line break, so that only its end can close it.
    private var isLater = false
    /// How many quotation marks there are without a backslash, the first one included.
    private var marks = 0
    private var endsWithMark = false, isEscaped = false

    /// Whether the next thing may be a command, which ends the string.
    var isBetweenLines: Bool { if case let .between(_, start) = place { start.allSatisfy(\.isWhitespace) } else { false } }
    /// In such a line an "@" begins nothing.
    var isGoingOn: Bool { isLater && place == .string && !endsWithMark }

    /// Writes one more character of the answer.
    mutating func read(_ scalar: Unicode.Scalar, into output: inout String.UnicodeScalarView) {
        switch place {
        case .elsewhere: if scalar == "\n" { self = Self() }
        case let .head(text): readHead(text, scalar)
        case .string where scalar == "\n" && isOpen: return place = .between(breaks: 1, start: "")
        case .string: readString(scalar)
        case let .between(breaks, start): return go(on: start, scalar, breaks, into: &output)
        }
        output.append(scalar)
    }

    /// What ends a string that went over lines and was never closed. Nothing for every other line.
    mutating func end() -> String {
        defer { self = Self() }
        switch place {
        case .head, .elsewhere: return ""
        case .string: return isGoingOn ? "\"" : ""
        case let .between(breaks, start):
            return start.allSatisfy(\.isWhitespace) ? "\"" : joint(breaks, isListed: false) + start + "\""
        }
    }

    // MARK: - Inside

    private mutating func readHead(_ text: String, _ scalar: Unicode.Scalar) {
        let isBlank = scalar.properties.isWhitespace
        if scalar == "\n" { return self = Self() }
        if text.isEmpty, isBlank { return }
        guard scalar == "\"" else {
            return place = (text.isEmpty && scalar != "@") || text.count > Self.longestHead ? .elsewhere : .head(text + String(scalar))
        }
        let words = text.split(whereSeparator: \.isWhitespace)
        guard let name = words.first, name == "@text" || name == "@code", words.count == 1 || (words.count == 2 && Int(words[1]) != nil) else {
            return place = .elsewhere
        }
        (place, isCode, isNumbered, marks) = (.string, name == "@code", words.count == 2, 1)
    }

    private mutating func readString(_ scalar: Unicode.Scalar) {
        if scalar == "\n" { return self = Self() }
        if scalar == "\"" {
            // In code a backslash at the end belongs to the command, so the mark after it still closes the string.
            (endsWithMark, marks) = (!isEscaped || isCode, isEscaped ? marks : marks + 1)
        } else if !scalar.properties.isWhitespace {
            endsWithMark = false
        }
        isEscaped = scalar == "\\" && !isEscaped
    }

    /// Whether a line break does not end the string. With an even number of marks it was closed, and something came after that.
    private var isOpen: Bool { !endsWithMark && (isLater || !marks.isMultiple(of: 2)) }

    private mutating func go(on start: String, _ scalar: Unicode.Scalar, _ breaks: Int, into output: inout String.UnicodeScalarView) {
        let isBreak = scalar == "\n", isBlankLine = start.allSatisfy(\.isWhitespace)
        if isBreak, isBlankLine { return place = .between(breaks: breaks + 1, start: "") }
        let text = isBreak ? start : start + String(scalar)
        let isListed = isCode ? (text.allSatisfy(\.isWhitespace) ? nil : false) : Self.isListed(text)
        guard isBreak || isListed != nil else { return place = .between(breaks: breaks, start: text) }
        output.append(contentsOf: joint(breaks, isListed: isListed ?? false).unicodeScalars)
        (place, isLater, endsWithMark, isEscaped) = (.string, true, false, false)
        for scalar in text.unicodeScalars { read(scalar, into: &output) }
        if isBreak { read(scalar, into: &output) }
    }

    private func joint(_ breaks: Int, isListed: Bool) -> String {
        if isCode { return String(repeating: "\"\n@code \"", count: breaks) }
        if isNumbered { return String(repeating: "\\n", count: breaks) }
        return isListed || breaks > 1 ? "\"\n@text \"" : "\\n"
    }

    /// Whether a line with this start is a point, a step or a heading. Nil as long as nobody knows.
    private static func isListed(_ start: String) -> Bool? {
        let text = start.drop(while: \.isWhitespace)
        guard let last = text.last else { return nil }
        if last.isWhitespace { return text.dropLast().wholeMatch(of: #/[-*•]|#{1,3}|\d{1,3}[.)]/#) != nil }
        return text.wholeMatch(of: #/[-*•]|#{1,3}|\d{1,3}[.)]?/#) == nil ? false : nil
    }
}
