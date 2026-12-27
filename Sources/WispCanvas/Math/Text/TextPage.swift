import WispMath

/// What is written on a board of text. Immutable, like the board it is on.
public struct TextPage: Equatable, Sendable {
    public struct Line: Equatable, Sendable, Identifiable {
        /// Counts from 1 in the order of arrival. A line that is sent again with its number is replaced, and the others keep theirs.
        public let number: Int
        public let content: TextLine
        public var id: String { String(number) }
    }

    public let lines: [Line]

    public init(lines: [Line] = []) { self.lines = lines }

    public var isEmpty: Bool { lines.isEmpty }
    public var isFull: Bool { lines.count >= TextLimits.lines }

    /// - Parameter number: The line that `new` takes the place of. Without new ones it is taken away. Nil adds them at the end.
    func applying(_ new: [TextLine], number: Int?) -> TextPage {
        guard let number else { return new.reduce(self) { $0.setting($1, at: ($0.lines.last?.number ?? 0) + 1) } }
        return setting(new.first, at: number)
    }

    private func setting(_ content: TextLine?, at number: Int) -> TextPage {
        guard let content else { return without(number) }
        let longer = putting(content, at: number)
        return longer.lines.count > TextLimits.lines ? self : longer
    }

    /// With this line in the place that its number says, however many there are.
    public func putting(_ content: TextLine, at number: Int) -> TextPage {
        let others = without(number).lines
        let before = others.filter { $0.number < number }
        return TextPage(lines: before + [Line(number: number, content: content)] + others.dropFirst(before.count))
    }

    public func without(_ number: Int) -> TextPage { TextPage(lines: lines.filter { $0.number != number }) }

    /// Whether everything on the other page is on this one, too.
    public func starts(with other: TextPage) -> Bool { lines.starts(with: other.lines) }
}

// MARK: - As text

extension TextPage {
    /// The lines of the stream that make it, each with its number, so that Claude can change one of them.
    var drawLines: [String] { lines.map { $0.content.drawLine(number: $0.number) } }

    /// What someone calls a part of it. The words of a mail or an essay are no names, there are too many of them.
    var spokenHeadings: [String] { lines.filter { $0.content.kind == .heading }.map { StyledText.plain($0.content.text) } }

    /// All of it, as it is read aloud.
    var spokenNames: [String] { lines.map { $0.content.kind == .code ? $0.content.text : StyledText.plain($0.content.text) } }

    public var hasMath: Bool { lines.contains { $0.content.kind != .code && StyledText.hasMath($0.content.text) } }

    /// As it is pasted into a mail or an editor: paragraphs with an empty line between them, and lists and code without one.
    public var plainText: String {
        zip([nil] + lines.map(Optional.some), lines).map { before, line in (before.map { Self.gap($0.content.kind, line.content.kind) } ?? "") + line.content.plainText }
            .joined()
    }

    /// Only the lines of code. Nil when there are none.
    public var code: String? {
        let code = lines.filter { $0.content.kind == .code }
        return code.isEmpty ? nil : code.map(\.content.text).joined(separator: "\n")
    }

    /// Only the code, as it stands on each of its cards.
    public var cards: [String] { runs.map { $0.joined(separator: "\n") } }

    /// With the lines before it that end with a backslash, because the shell reads all of them as one.
    public var lastLineOfCode: String? {
        guard let run = runs.last else { return nil }
        let before = run.dropLast().reversed().prefix { $0.hasSuffix("\\") }
        return (before.reversed() + run.suffix(1)).joined(separator: "\n")
    }

    private var runs: [[String]] {
        lines.split { $0.content.kind != .code }.map { $0.map(\.content.text) }
    }

    private static func gap(_ before: TextLine.Kind, _ next: TextLine.Kind) -> String {
        let isTight = before == .heading || (before == .code && next == .code) || (before.isListed && next.isListed)
        return isTight && next != .heading ? "\n" : "\n\n"
    }
}

extension TextLine.Kind {
    var isListed: Bool {
        switch self {
        case .point, .step: true
        case .heading, .paragraph, .code: false
        }
    }
}

private extension TextLine {
    var plainText: String {
        switch kind {
        case .code: text
        case .heading: StyledText.plain(text)
        case .paragraph, .point, .step: StyledText.plain(written)
        }
    }
}

public extension LiveBoard {
    /// The same board with something else written on it.
    func writing(_ page: TextPage) -> LiveBoard { LiveBoard(ink: ink, math: math.writing(page)) }

    /// The page that this board shows, or nil for a board of another kind.
    var page: TextPage? { content == .text ? math.page : nil }
}
