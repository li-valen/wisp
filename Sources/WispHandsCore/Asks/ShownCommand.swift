import Foundation

/// A line that a step sends off in a terminal, and what the question about it shows. Whoever says yes has to have seen why it asks, so the commands
/// that delete or change something are all there, and of the others only "…".
struct ShownCommand {
    let line: String
    /// The files that were downloaded before, by name, with the line that did it.
    let downloads: [String: String]

    init(_ line: String, after downloads: [String: String] = [:]) { (self.line, self.downloads) = (line, downloads) }

    var isRisky: Bool { !reasons(for: line).isEmpty }
    var changes: [MacChange] { ShellCommands.changes(of: line, after: Set(downloads.keys)) }

    /// The commands that matter, each as it was written, with "…" for what is left out.
    var pieces: [String] {
        let all = ShellCommands(line).texts, kept = kept(of: all)
        // A script that was saved in a step before says nothing about where it is from.
        let origins = downloads.filter { name, _ in changes.contains(.script) && all.contains { $0.contains(name) } }.map(\.value).sorted()
        return origins + all.indices.reduce(into: [String]()) { pieces, index in
            if kept.contains(index) { pieces.append(all[index]) } else if pieces.last != Self.gap { pieces.append(Self.gap) }
        }
    }

    static let gap = "…"

    // MARK: - Which of them

    private func reasons(for text: String) -> Set<String> {
        let changes = ShellCommands.changes(of: text, after: Set(downloads.keys)).map { "\($0)" }
        return Set(changes + (ShellLine.deletesForGood(text) ? ["delete"] : []))
    }

    private func kept(of all: [String]) -> Set<Int> {
        let risky = Set(all.indices.filter { !reasons(for: all[$0]).isEmpty }), whole = reasons(for: line)
        let text = { (indices: Set<Int>) in indices.sorted().map { all[$0] }.joined(separator: "\n") }
        // One may save a script and another one run it. Then neither says so alone.
        var kept = risky
        if reasons(for: text(risky)) != whole {
            kept = Set(all.indices).subtracting(risky).sorted().reduce(Set(all.indices)) { kept, index in
                reasons(for: text(kept.subtracting([index]))) == whole ? kept.subtracting([index]) : kept
            }
        }
        return kept.union(risky.flatMap { Self.explaining($0, among: all) })
    }

    /// "rm -rf *" says nothing without the folder it is in, and "rm $file" nothing without the line that says which file.
    private static func explaining(_ index: Int, among all: [String]) -> [Int] {
        guard ShellLine.deletesForGood(all[index]) else { return [] }
        let names = names(in: all[index])
        let setting = all.indices.prefix(index).filter { earlier in all[earlier].split { !$0.isLetter && !$0.isNumber && $0 != "_" }.contains { names.contains(String($0)) } }
        let words = all[index].split(separator: " ").dropFirst().filter { !$0.hasPrefix("-") }
        let isAnywhere = words.last.map { "/~$".contains($0.first ?? " ") || $0.hasPrefix("\"/") || $0.hasPrefix("'/") } ?? false
        let folder = isAnywhere ? nil : all.indices.prefix(index).last { all[$0].hasPrefix("cd ") }
        return setting + [folder].compactMap { $0 }
    }

    /// Of "$file" and "${file}".
    private static func names(in text: String) -> Set<String> {
        Set(text.split(separator: "$", omittingEmptySubsequences: false).dropFirst().map { piece in
            String(piece.drop { $0 == "{" }.prefix { $0.isLetter || $0.isNumber || $0 == "_" })
        }.filter { !$0.isEmpty })
    }

    // MARK: - For the question

    /// More than that nobody reads. The rest are counted.
    private static let most = 5
    private static let room = 180

    static func text(of commands: [ShownCommand]) -> String {
        let pieces = commands.filter(\.isRisky).flatMap(\.pieces)
        let places = pieces.indices.filter { pieces[$0] != gap }
        guard let last = places.count > most ? places[most - 1] : pieces.indices.last else { return "" }
        let text = pieces[...last].reduce("") { text, piece in
            if piece == gap { return text.hasSuffix(gap) ? text : text.isEmpty ? gap : text + " " + gap }
            return text + (text.isEmpty ? "" : text.hasSuffix(gap) ? " " : "\n") + ShortCommand(piece).text(in: room / min(places.count, most))
        }
        return places.count > most ? text + "\nand \(places.count - most) more" : text
    }
}

/// One command, shorter. It loses what says least: the middle of long words, and words from its middle.
struct ShortCommand {
    private let whole: String

    init(_ text: String) {
        // Nothing in it ends the quote around it.
        whole = ElementListText.oneLine(text, limit: 10_000).filter { !"“”".contains($0) }
    }

    func text(in room: Int) -> String {
        guard whole.count > room else { return whole }
        let words = whole.split(separator: " ").map { Self.short(String($0)) }
        guard words.joined(separator: " ").count > room else { return words.joined(separator: " ") }
        let telling = Self.telling(words)
        var left = room - telling.reduce(0) { $0 + words[$1].count + 3 }
        let others = words.indices.filter { !telling.contains($0) }.prefix { left -= words[$0].count + 1; return left > 0 }
        let kept = telling.union(others)
        return words.indices.reduce(into: [String]()) { found, index in
            if kept.contains(index) { found.append(words[index]) } else if found.last != ShownCommand.gap { found.append(ShownCommand.gap) }
        }.joined(separator: " ")
    }

    private static let longestWord = 48

    /// An address begins with whose it is, and a path ends with what it is.
    private static func short(_ word: String) -> String {
        word.count > longestWord ? word.prefix(longestWord * 2 / 3) + "…" + word.suffix(longestWord / 3 - 1) : word
    }

    private static let verbs: Set<String> = [
        "sudo", "doas", "rm", "dd", "shred", "unlink", "truncate", "srm", "diskutil", "git", "-delete", "--delete", "shutdown", "reboot", "halt", "launchctl", "osascript", "killall", "curl", "wget", "|",
    ]

    /// Its beginning and end, every address, and the commands that delete or change something with what stands right behind them.
    private static func telling(_ words: [String]) -> Set<Int> {
        let verbs = words.indices.filter { index in Self.verbs.contains(words[index].trimmingCharacters(in: CharacterSet(charactersIn: "\"'();`$"))) }
        let addresses = words.indices.filter { words[$0].contains("://") }
        let all = verbs.prefix(4).flatMap { [$0, $0 + 1, $0 + 2] } + addresses.prefix(2) + [0, 1, words.count - 2, words.count - 1]
        return Set(all.filter(words.indices.contains))
    }
}
