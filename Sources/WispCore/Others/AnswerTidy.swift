/// Takes away what other models put around draw lines and steps although they are told not to: code fences, spaces, bullets and quotes. Also thoughts that a local
/// model writes in front of its answer. Claude's answers never come through here.
///
/// Everything else goes on unchanged, a fence around real code included. Only the start of a line is held, until it is clear what it is. Where the answer is cut
/// into pieces never changes the result.
public struct AnswerTidy: Sendable {
    private enum Place {
        /// Nothing but blanks came so far.
        case beginning
        case thoughts
        case lineStart
        /// In the rest of a line, which goes on as it is.
        case inLine
        /// In a draw line that stood between marks. Those at its end go as well.
        case marked
    }

    private enum Fence {
        case none
        /// The line that opened it, and blank ones, until it is known what is in it.
        case opened(String)
        case aroundCode
        case taken
    }

    private enum Start { case unknown, words, command(from: Int, isMarked: Bool) }

    private static let (opening, closing) = ("<think>", "</think>")
    private static let blanks: Set<Character> = [" ", "\t", "\u{a0}"]
    private static let marks: Set<Character> = ["`", "*"]
    private static let bullets: Set<Character> = ["-", ">", "\u{2022}"]
    private static let fences = ["```", "~~~"]
    /// No name of a command is longer, and no more stands before one.
    private static let longestStart = 48

    private let isCommand: @Sendable (String) -> Bool
    private var place = Place.beginning
    private var fence = Fence.none
    private var held = ""
    /// Thoughts were taken away, and the blank lines behind them go as well.
    private var hasThought = false

    /// - Parameter isCommand: Whether a word behind an "@" begins a draw line or a step.
    public init(isCommand: @escaping @Sendable (String) -> Bool) { self.isCommand = isCommand }

    public mutating func feed(_ piece: String) -> String {
        // "\r\n" is one Character, and the pieces may be cut in the middle of it.
        piece.unicodeScalars.reduce(into: "") { output, scalar in output += read(Character(scalar)) }
    }

    /// Hands over what is left. Thoughts that never ended stay out.
    public mutating func finish() -> String {
        defer { self = AnswerTidy(isCommand: isCommand) }
        switch place {
        case .thoughts: return ""
        case .beginning, .lineStart: return beganLine(held, isWhole: true)
        case .inLine: return held
        case .marked: return Self.withoutEnd(held)
        }
    }

    private mutating func read(_ sign: Character) -> String {
        switch place {
        case .beginning: return readBeginning(sign)
        case .thoughts:
            held = String((held + String(sign)).suffix(Self.closing.count))
            if held == Self.closing { (place, held, hasThought) = (.beginning, "", true) }
            return ""
        case .lineStart: return readStart(sign)
        case .inLine:
            if sign == "\n" { place = .lineStart }
            return String(sign)
        case .marked: return readMarked(sign)
        }
    }

    // MARK: - Thoughts

    private mutating func readBeginning(_ sign: Character) -> String {
        if hasThought, held.isEmpty, sign.isWhitespace { return "" }
        held.append(sign)
        let begun = held.drop { $0.isWhitespace }
        if begun == Self.opening {
            (place, held) = (.thoughts, "")
            return ""
        }
        if Self.opening.hasPrefix(begun) { return "" }
        return replay()
    }

    /// It is an ordinary answer, so what was held is read as such.
    private mutating func replay() -> String {
        let text = held
        (place, held) = (.lineStart, "")
        return text.unicodeScalars.reduce(into: "") { output, scalar in output += read(Character(scalar)) }
    }

    // MARK: - Lines

    private mutating func readStart(_ sign: Character) -> String {
        held.append(sign)
        if sign == "\n" { return beganLine(held, isWhole: true) }
        let begun = held.drop { Self.blanks.contains($0) }
        if Self.fences.contains(where: { $0.hasPrefix(begun) }) || Self.isFence(held) { return "" }  // its whole line has to be known
        return beganLine(held, isWhole: false)
    }

    /// Decides about the start of a line, or about a whole one.
    private mutating func beganLine(_ line: String, isWhole: Bool) -> String {
        if isWhole, Self.isFence(line), !Self.hasTextBetween(line) { return tookFence(line) }
        if isWhole, case let .opened(before) = fence, line.allSatisfy(\.isWhitespace) {
            (fence, held, place) = (.opened(before + line), "", .lineStart)
            return ""
        }
        if case .aroundCode = fence { return goOn(with: line) }
        switch start(of: line, isWhole: isWhole) {
        case .unknown: return ""
        case .words: return goOn(with: line)
        case let .command(from, isMarked):
            if case .opened = fence { fence = .taken }
            let command = String(line.dropFirst(from))
            guard isMarked else { return goOn(with: command) }
            (place, held) = (.marked, "")
            return command.reduce(into: "") { output, sign in output += readMarked(sign) } + (isWhole && place == .marked ? endMarked() : "")
        }
    }

    private mutating func goOn(with line: String) -> String {
        var before = ""
        if case let .opened(lines) = fence { (before, fence) = (lines, .aroundCode) }
        (held, place) = ("", line.last == "\n" ? .lineStart : .inLine)
        return before + line
    }

    /// Looks for a command behind blanks, bullets and marks.
    private func start(of line: String, isWhole: Bool) -> Start {
        let signs = Array(line)
        let from = signs.firstIndex { !Self.blanks.contains($0) && !Self.marks.contains($0) && !Self.bullets.contains($0) } ?? signs.count
        guard from < signs.count else { return isWhole || signs.count > Self.longestStart ? .words : .unknown }
        guard signs[from] == "@" else { return .words }
        let word = String(signs[(from + 1)...].prefix { $0.isLetter || $0.isNumber })
        let isEnded = from + 1 + word.count < signs.count
        guard isEnded || isWhole || signs.count > Self.longestStart else { return .unknown }
        return isCommand(word) ? .command(from: from, isMarked: from > 0 && Self.marks.contains(signs[from - 1])) : .words
    }

    // MARK: - Fences

    private static func isFence(_ line: String) -> Bool {
        let begun = line.drop { blanks.contains($0) }
        return fences.contains { begun.hasPrefix($0) }
    }

    /// "```@circle 1 2```" is no fence.
    private static func hasTextBetween(_ line: String) -> Bool { line.drop { blanks.contains($0) || $0 == "`" }.contains("`") }

    private mutating func tookFence(_ line: String) -> String {
        (held, place) = ("", .lineStart)
        switch fence {
        case .none:
            fence = .opened(line)
            return ""
        case let .opened(lines):  // there was nothing in it
            fence = .none
            return lines + line
        case .aroundCode:
            fence = .none
            return line
        case .taken:
            fence = .none
            return ""
        }
    }

    // MARK: - Marks behind a command

    private mutating func readMarked(_ sign: Character) -> String {
        if sign == "\n" {
            let rest = endMarked()
            place = .lineStart
            return rest + "\n"
        }
        if Self.marks.contains(sign) || sign.isWhitespace {
            held.append(sign)
            return ""
        }
        defer { held = "" }
        return held + String(sign)
    }

    private mutating func endMarked() -> String {
        defer { held = "" }
        return Self.withoutEnd(held)
    }

    private static func withoutEnd(_ held: String) -> String { held.contains { marks.contains($0) } ? "" : held }
}
