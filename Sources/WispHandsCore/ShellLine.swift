/// Finds the commands in a line for the terminal that delete something for good: `rm`, `dd`, `mkfs`, `diskutil erase`,
/// `git clean` and `git reset --hard`. It reads words, not shell grammar, so when in doubt it says yes.
enum ShellLine {
    private static let separators = Set(";|&(){}`\n\r")
    private static let quoting = Set("\"'\\")
    /// Commands with an `rm` of their own, which can be undone or only prints something.
    private static let otherTools: Set<String> = ["git", "npm", "pnpm", "yarn", "brew", "man", "which"]

    static func deletesForGood(_ line: String) -> Bool {
        line.filter { !quoting.contains($0) }.split(whereSeparator: separators.contains).contains { command in
            let words = command.split(whereSeparator: \.isWhitespace).map { $0.lowercased() }
            return removes(words) || erasesDisk(words) || discardsWork(words)
        }
    }

    private static func removes(_ words: [String]) -> Bool {
        words.indices.contains { index in
            // As /bin/rm too.
            let name = words[index].split(separator: "/").last ?? ""
            guard name == "rm" else { return name == "dd" || name == "mkfs" || name.hasPrefix("mkfs.") }
            return index == 0 || !otherTools.contains(words[index - 1])
        }
    }

    private static func erasesDisk(_ words: [String]) -> Bool {
        guard let start = words.firstIndex(of: "diskutil") else { return false }
        return words[start...].contains { $0.contains("erase") }
    }

    private static func discardsWork(_ words: [String]) -> Bool {
        guard let start = words.firstIndex(of: "git") else { return false }
        let rest = afterOptions(words[(start + 1)...])
        return rest.first == "clean" || (rest.first == "reset" && rest.contains("--hard"))
    }

    /// Skips options between `git` and its command. Of those with a value, `-C folder` and `-c setting` are the usual ones.
    private static func afterOptions(_ words: ArraySlice<String>) -> ArraySlice<String> {
        var rest = words
        while let first = rest.first, first.hasPrefix("-") {
            rest = rest.dropFirst(first == "-c" ? 2 : 1)
        }
        return rest
    }
}
