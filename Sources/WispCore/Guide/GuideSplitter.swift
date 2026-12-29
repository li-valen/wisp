/// A part of a streamed answer: what goes on to the screen and the voice, or a line of a guide.
public enum GuidePiece: Equatable, Sendable {
    /// Never empty, and may stop anywhere.
    case text(String)
    case line(GuideLine)
}

/// Takes the lines of a guide out of a streamed answer. Where the stream was cut never changes the result.
///
/// In a line of its own such a line is taken out whatever it says, because nobody may ever hear one. Behind a sentence it only counts if it makes sense,
/// as "the @next tag" does not. In a draw line it is never one.
public struct GuideSplitter: Sendable {
    /// Longer than any real one. What is longer still is given on, so that nothing fills the memory.
    private static let longest = 2000

    /// Where the next sign stands.
    private enum Place { case lineStart, words, inWord, drawing }

    /// The end of the text so far, if it may still become a line of a guide.
    private let pending: String
    private let place: Place

    public init() { self.init(pending: "", place: .lineStart) }

    private init(pending: String, place: Place) { (self.pending, self.place) = (pending, place) }

    /// Returns the splitter to use for the next piece, and what is certain by now.
    public func appending(_ chunk: String) -> (GuideSplitter, [GuidePiece]) {
        let all = Array((pending + chunk).unicodeScalars)
        var (pieces, text) = ([GuidePiece](), String.UnicodeScalarView())
        var (index, place) = (0, place)
        while index < all.count {
            if all[index] == "@", place == .lineStart || place == .words {
                switch Self.reading(all[index...], isOwnLine: place == .lineStart) {
                case .unfinished:
                    return (GuideSplitter(pending: String(String.UnicodeScalarView(all[index...])), place: place), pieces + Self.words(text))
                case let .lines(lines, end):
                    pieces += Self.words(text) + lines.map(GuidePiece.line)
                    (text, index) = (.init(), end)
                    continue
                case .words: break
                }
            }
            text.append(all[index])
            place = Self.place(behind: all[index], from: place)
            index += 1
        }
        return (GuideSplitter(pending: "", place: place), pieces + Self.words(text))
    }

    /// What is left at the end of the answer.
    public func finish() -> [GuidePiece] {
        guard !pending.isEmpty else { return [] }
        let rest = Array(pending.unicodeScalars) + ["\n"]
        guard case let .lines(lines, _) = Self.reading(rest[...], isOwnLine: place == .lineStart) else { return [.text(pending)] }
        return lines.map(GuidePiece.line)
    }

    private static func place(behind scalar: Unicode.Scalar, from place: Place) -> Place {
        if scalar == "\n" { return .lineStart }
        if place == .drawing || (place == .lineStart && scalar == "@") { return .drawing }
        if scalar.properties.isWhitespace { return place == .lineStart ? .lineStart : .words }
        return .inWord
    }

    private enum Reading {
        case unfinished, words
        /// With the index of what comes after them.
        case lines([GuideLine], end: Int)
    }

    private static func reading(_ text: ArraySlice<Unicode.Scalar>, isOwnLine: Bool) -> Reading {
        guard text.count <= longest || text.prefix(longest).contains("\n") else { return .words }
        let word = text.prefix { !$0.properties.isWhitespace }
        let start = String(String.UnicodeScalarView(word)).lowercased(), isWhole = word.count < text.count
        guard GuideMark.allCases.contains(where: { isWhole ? $0.rawValue == start : $0.rawValue.hasPrefix(start) }) else { return .words }
        guard let end = text.firstIndex(of: "\n") else { return .unfinished }
        let lines = parts(of: text[..<end]).compactMap(GuideLine.init)
        // In a line of its own it takes the line break along. Behind a sentence the break still ends the sentence.
        if isOwnLine { return .lines(lines, end: end + 1) }
        return lines.isEmpty ? .words : .lines(lines, end: end)
    }

    /// Claude may write two of them into one line.
    private static func parts(of line: ArraySlice<Unicode.Scalar>) -> [String] {
        var (parts, part) = ([String](), String.UnicodeScalarView())
        var (isQuoted, last) = (false, Unicode.Scalar(" "))
        for scalar in line {
            if scalar == "\"", last != "\\" { isQuoted.toggle() }
            if scalar == "@", !isQuoted, last == " " {
                parts.append(String(part))
                part = .init()
            }
            part.append(scalar)
            last = scalar
        }
        return parts + [String(part)]
    }

    private static func words(_ text: String.UnicodeScalarView) -> [GuidePiece] { text.isEmpty ? [] : [.text(String(text))] }
}
