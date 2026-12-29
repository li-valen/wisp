import Foundation

/// Something that a person says to Wisp, and what counts as having understood it.
struct Sentence: Equatable, Sendable {
    enum Kind: String, CaseIterable, Sendable { case command, app, screen, math, name, number, hesitation, long, trap }

    let id: String
    let kind: Kind
    /// What the made voices say. It can be spelled the way it sounds.
    let spoken: String
    /// What should be written. Words that must not be missed stand in braces, and other right spellings in brackets: [okay|ok].
    let written: String

    var isCommand: Bool { kind == .command }

    /// One sentence per line: kind, what is written, and what is spoken if that is spelled another way.
    static func parse(_ text: String) -> [Sentence] {
        text.split(separator: "\n").enumerated().compactMap { index, line in
            let parts = line.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, let kind = Kind(rawValue: parts[0]) else { return nil }
            let sides = parts[1].components(separatedBy: " // ")
            let written = sides[0]
            let spoken = sides.count > 1 ? sides[1] : Reference.plain(written)
            return Sentence(id: "s\(index < 9 ? "0" : "")\(index + 1)", kind: kind, spoken: spoken, written: written)
        }
    }
}
