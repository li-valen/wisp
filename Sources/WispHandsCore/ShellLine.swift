/// Finds the commands in a line for the terminal that delete something for good: `rm` and its like, `dd`, `mkfs`, `diskutil erase`, `find
/// -delete`, `rsync --delete`, emptying a file with `>`, and what `git` throws away. It reads words, not shell grammar, so when in doubt it
/// says yes.
enum ShellLine {
    /// Between two commands in one line.
    static let separator = ";"
    private static let separators = Set(";|&(){}`\n\r")
    private static let quoting = Set("\"'\\")
    /// Commands with an `rm` of their own, which can be undone or only prints something.
    private static let otherTools: Set<String> = ["git", "npm", "pnpm", "yarn", "brew", "man", "which"]
    /// Overwrite or empty a file, or let go of its last name.
    private static let erasers: Set<String> = ["dd", "mkfs", "shred", "unlink", "truncate", "srm"]
    /// Print nothing, so a `>` behind one of them leaves an empty file.
    private static let silent: Set<String> = [":", "true"]

    static func deletesForGood(_ line: String) -> Bool {
        line.filter { !quoting.contains($0) }.split(whereSeparator: separators.contains).contains { command in
            let words = command.split(whereSeparator: \.isWhitespace).map { $0.lowercased() }
            return removes(words) || erasesDisk(words) || discardsWork(words) || deletesAlong(words) || empties(words)
        }
    }

    private static func removes(_ words: [String]) -> Bool {
        words.indices.contains { index in
            // As /bin/rm too.
            let name = words[index].split(separator: "/").last ?? ""
            guard name == "rm" || erasers.contains(String(name)) else { return name.hasPrefix("mkfs.") }
            return index == 0 || !otherTools.contains(words[index - 1])
        }
    }

    /// `find . -name "*.log" -delete` and `rsync -a --delete a b`.
    private static func deletesAlong(_ words: [String]) -> Bool {
        words.contains("find") && words.contains("-delete") || words.contains("rsync") && words.contains { $0.hasPrefix("--delete") }
    }

    /// `> notes.txt` leaves nothing of the file. After a command that prints something it mostly makes a new one.
    private static func empties(_ words: [String]) -> Bool {
        guard let first = words.first else { return false }
        let rest = silent.contains(first) ? words.dropFirst().first ?? "" : first
        return rest.hasPrefix(">") && !rest.hasPrefix(">>")
    }

    private static func erasesDisk(_ words: [String]) -> Bool {
        guard let start = words.firstIndex(of: "diskutil") else { return false }
        return words[start...].contains { $0.contains("erase") }
    }

    private static func discardsWork(_ words: [String]) -> Bool {
        guard let start = words.firstIndex(of: "git") else { return false }
        let rest = afterOptions(words[(start + 1)...])
        switch rest.first {
        case "clean": return true
        case "reset": return rest.contains("--hard")
        case "stash": return rest.contains("drop") || rest.contains("clear")
        // Of files, and not of a branch.
        case "checkout": return rest.contains("--") || rest.contains(".") || rest.contains("-f") || rest.contains("--force")
        // Only taking something out of the next commit loses nothing.
        case "restore": return !rest.contains("--staged") || rest.contains("--worktree")
        default: return false
        }
    }

    /// Skips options between `git` and its command. Of those with a value, `-C folder` and `-c setting` are the usual ones.
    private static func afterOptions(_ words: ArraySlice<String>) -> ArraySlice<String> {
        var rest = words
        while let first = rest.first, first.hasPrefix("-") {
            rest = rest.dropFirst(first == "-c" ? 2 : 1)
        }
        return rest
    }

    // MARK: - A line on the screen

    /// How many rows a long command is looked for.
    private static let mostRows = 5

    /// The command that stands on the last line of a terminal, without its prompt: a folder in that may be called like a command. A long
    /// one takes several rows, so the rows above count too, from the one with the prompt on. Nil when there is nothing.
    static func last(in text: String) -> String? {
        let rows = text.suffix(mostRows * 1_000).split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }.suffix(mostRows)
        guard let end = rows.last else { return nil }
        guard let start = rows.lastIndex(where: { $0.endOfPrompt != nil }), let prompt = rows[start].endOfPrompt else { return String(end) }
        let command = ([rows[start][prompt...]] + rows[(start + 1)...]).joined(separator: " ")
        return command.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

private extension Substring {
    /// Behind the sign that ends a prompt. In a command "$" and ">" mostly have something right behind them.
    var endOfPrompt: Index? {
        let end = indices.first { index in
            let next = self.index(after: index)
            return "%$#>❯➜λ»".contains(self[index]) && (next == endIndex || self[next].isWhitespace)
        }
        return end.map { index(after: $0) }
    }
}
