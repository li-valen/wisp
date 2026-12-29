import Foundation

/// One line of Claude's that Wisp then carries out by itself, against live pictures: `@do reflex 60 "Hitting each target" each(640,312)`.
/// HANDS.md, section 12, has the rules.
public struct ReflexOrder: Equatable, Sendable {
    static let verb = "reflex"

    /// The most it may take.
    public let seconds: Int
    /// What the person reads while it runs.
    public let words: String
    /// JavaScript. It only ever comes from Claude's own reply: what stands on a page is never run.
    public let script: String

    public init(seconds: Int, words: String, script: String) {
        (self.seconds, self.words, self.script) = (min(max(seconds, 1), ReflexLimits.seconds), words, script)
    }

    /// Whether the line is about this at all, right or wrong.
    static func isMeant(in line: String, mark: StepMark) -> Bool {
        let words = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        return words.count > 1 && words[0] == mark.text && words[1].lowercased() == verb
    }

    /// What it is as far as pages go: a click somewhere.
    static let asStep = HandCommand.click(.pixel(PicturePixel(x: 0, y: 0)))

    /// Reads the line as it stands: a script has quotes and signs of its own, so it is never cut into words. Nil if anything is missing.
    init?(line: String, mark: StepMark) {
        guard Self.isMeant(in: line, mark: mark) else { return nil }
        let head = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
        guard head.count == 4, let seconds = Int(head[2]), seconds > 0 else { return nil }
        let rest = head[3].drop { $0 == " " }
        guard rest.first == "\"", let end = rest.dropFirst().firstIndex(of: "\"") else { return nil }
        let words = ElementListText.oneLine(String(rest[rest.index(after: rest.startIndex)..<end]), limit: ReflexLimits.words)
        let script = rest[rest.index(after: end)...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, !script.isEmpty, script.utf8.count <= ReflexLimits.script else { return nil }
        self.init(seconds: seconds, words: words, script: script)
    }
}

public enum ReflexLimits {
    public static let seconds = 300
    static let words = 60
    static let script = 4_000
    /// For each task.
    static let programs = 3
    public static let clicks = 5_000
    public static let clicksInASecond = 400
    public static let letters = 2_000
    /// Of one call.
    public static let lettersAtOnce = 200
}
