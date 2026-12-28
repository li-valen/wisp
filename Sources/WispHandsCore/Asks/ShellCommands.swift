/// A line for the terminal, cut into its commands as a shell would: what is in quotes stays together, and what is in "$(...)" as well.
struct ShellCommands {
    /// Words of one command.
    typealias Command = [String]

    /// What ";", "&&", "||", "&", brackets and line breaks set apart, each with the commands that "|" joins.
    private(set) var pipes: [[Command]] = [[[]]]
    private var word: String?
    private var quote: Character?
    /// How many brackets of a "$(" or "<(" are open.
    private var depth = 0
    private var isInBackticks = false

    init(_ line: String) {
        var rest = Substring(line.prefix(Self.longest))
        while let sign = rest.popFirst() { take(sign, before: &rest) }
        endWord()
    }

    /// Longer ones are no commands. Nobody waits for the end of one.
    private static let longest = 10_000

    private mutating func take(_ sign: Character, before rest: inout Substring) {
        if sign == "\\", quote != "'" { return add(rest.popFirst() ?? sign) }
        if depth > 0 || isInBackticks { return takeInside(sign) }
        if let quote {
            if sign == quote { self.quote = nil } else { begin(sign, before: &rest) }
            return
        }
        switch sign {
        case "\"", "'": (quote, word) = (sign, word ?? "")
        case "#" where word == nil: rest = rest.drop { !$0.isNewline }
        case ";", "(", ")", "{", "}": endPipe()
        case "&" where word?.last == ">": add(sign)
        case "&": endPipe()
        case "|":
            if rest.first == "|" { rest.removeFirst(); return endPipe() }
            if rest.first == "&" { rest.removeFirst() }
            endCommand()
        case _ where sign.isNewline: endPipe()
        case _ where sign.isWhitespace: endWord()
        case ">", "<":
            // "2>" is one sign, and "x>" two.
            if word.map({ !$0.allSatisfy { $0.isNumber || $0 == sign } }) ?? false { endWord() }
            begin(sign, before: &rest)
            if depth == 0, let next = rest.first, next != sign, next != "&", next != "(" { endWord() }
        default: begin(sign, before: &rest)
        }
    }

    /// "$(", "<(", ">(" and "`" begin something that runs by itself and belongs to this word all the same.
    private mutating func begin(_ sign: Character, before rest: inout Substring) {
        add(sign)
        if sign == "`", quote != "'" { isInBackticks = true }
        guard quote != "'", "$<>=".contains(sign), rest.first == "(" else { return }
        add(rest.removeFirst())
        depth = 1
    }

    private mutating func takeInside(_ sign: Character) {
        add(sign)
        if isInBackticks { isInBackticks = sign != "`"; return }
        if sign == "(" { depth += 1 }
        if sign == ")" { depth -= 1 }
    }

    private mutating func add(_ sign: Character) { word = (word ?? "") + String(sign) }

    private mutating func endWord() {
        guard let word else { return }
        pipes[pipes.count - 1][pipes[pipes.count - 1].count - 1].append(word)
        self.word = nil
    }

    private mutating func endCommand() {
        endWord()
        pipes[pipes.count - 1].append([])
    }

    private mutating func endPipe() {
        endWord()
        if pipes.last != [[]] { pipes.append([[]]) }
    }
}
