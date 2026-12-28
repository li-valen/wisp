// How a script from the internet gets into a shell comes from Freefall's safety/gate.py (MIT, see THIRD_PARTY.md).

/// What the commands of a line change about the Mac itself. It knows the usual spellings and not all of them.
extension ShellCommands {
    /// - Parameter saved: The files that were downloaded before, by name.
    static func changes(of line: String, after saved: Set<String> = []) -> [MacChange] {
        // Nearly all lines have none of these words, and need no closer look.
        let plain = line.lowercased().filter { !"\\\"'".contains($0) }
        guard hints.contains(where: plain.contains) || saved.contains(where: plain.contains) else { return [] }
        let pipes = ShellCommands(line).pipes
        let found = pipes.flatMap { pipe in pipe.flatMap { ShellProgram($0).map(\.changes) ?? [] } }
        let isScript = pipes.contains(where: runsDownload) || runsSavedDownload(pipes, after: saved)
        return found + (isScript ? [.script] : [])
    }

    /// The names of the files in which it saves what it downloads.
    static func downloads(of line: String) -> Set<String> {
        guard ["curl", "wget"].contains(where: line.lowercased().contains) else { return [] }
        return Set(ShellCommands(line).pipes.flatMap(savedNames)).subtracting(["", "null", "-"])
    }

    private static let hints = [
        "sudo", "doas", "administrator privileges", "shutdown", "reboot", "halt", "poweroff", "osascript", "launchctl", "loginwindow", "curl", "wget",
    ]

    // MARK: - A script straight from the internet

    /// `curl https://x.sh | sh`, `bash -c "$(curl https://x.sh)"` and `source <(curl https://x.sh)`.
    private static func runsDownload(_ pipe: [Command]) -> Bool {
        let programs = pipe.map(ShellProgram.init)
        let first = programs.firstIndex { $0?.isDownload == true } ?? programs.count
        return programs.dropFirst(first + 1).contains { $0?.runsItsInput == true } || programs.contains { $0?.runsDownloadedText == true }
    }

    /// `curl -o a.sh https://x.sh && sh a.sh`.
    private static func runsSavedDownload(_ pipes: [[Command]], after earlier: Set<String>) -> Bool {
        var saved = earlier
        for pipe in pipes {
            if pipe.compactMap(ShellProgram.init).contains(where: { $0.runs(oneOf: saved) }) { return true }
            saved.formUnion(savedNames(of: pipe))
        }
        return false
    }

    private static func savedNames(of pipe: [Command]) -> [String] {
        let programs = pipe.compactMap(ShellProgram.init)
        return programs.contains(where: \.isDownload) ? programs.flatMap(\.savedNames) : []
    }
}

/// The program that a command starts, behind `sudo`, `env` and the like.
struct ShellProgram {
    let name: String
    private let path: String
    private let arguments: [String]
    /// The files behind ">".
    private let outputs: [String]
    private let isAdministrator: Bool

    init?(_ command: ShellCommands.Command) {
        var rest = command[...]
        var isAdministrator = false
        while let word = rest.first {
            let name = Self.name(of: word)
            let isSetting = word.contains("=") && word.first?.isLetter == true
            guard Self.wrappers.contains(name) || isSetting else { break }
            isAdministrator = isAdministrator || ["sudo", "doas"].contains(name)
            rest = rest.dropFirst()
            while !isSetting, let option = rest.first, option.hasPrefix("-") || option.allSatisfy(\.isNumber) {
                rest = rest.dropFirst(Self.optionsWithValue.contains(option) ? 2 : 1)
            }
        }
        // `sudo -i` alone opens a shell that may do everything.
        guard rest.first != nil || isAdministrator else { return nil }
        path = rest.first ?? "sudo"
        name = Self.name(of: path)
        (arguments, outputs) = Self.withoutRedirections(rest.dropFirst())
        self.isAdministrator = isAdministrator
    }

    /// What stands behind "<" is read like an argument: `sh < a.sh`.
    private static func withoutRedirections(_ words: ArraySlice<String>) -> ([String], [String]) {
        let found = words.reduce(into: (arguments: [String](), outputs: [String](), isOutput: false)) { found, word in
            let isSign = !word.isEmpty && word.allSatisfy { $0.isNumber || "<>".contains($0) } && word.contains { "<>".contains($0) }
            if found.isOutput { found.outputs.append(word) } else if !isSign, !word.contains(">&") { found.arguments.append(word) }
            found.isOutput = isSign && word.contains(">")
        }
        return (found.arguments, found.outputs)
    }

    private static func name(of word: String) -> String { word.split(separator: "/").last.map { $0.lowercased() } ?? "" }

    private static let wrappers: Set<String> = [
        "sudo", "doas", "env", "command", "exec", "nohup", "time", "nice", "xargs", "caffeinate", "arch", "stdbuf", "timeout", "builtin", "noglob", "then", "do", "else", "if",
        "while", "!",
    ]
    private static let optionsWithValue: Set<String> = ["-u", "-g", "-h", "-p", "-C", "-n", "-I", "-S", "-L"]

    // MARK: - The Mac itself

    var changes: [MacChange] {
        if let change = systemChange { return [change] }
        let inside = shellText.map { ShellCommands.changes(of: $0) } ?? []
        let isAsked = name == "osascript" && text.contains("administrator privileges")
        return (isAdministrator || isAsked ? [.administrator] : []) + inside.filter { $0 != .administrator || !isAdministrator }
    }

    /// `sudo shutdown -r now` restarts the Mac, whoever does it.
    private var systemChange: MacChange? {
        switch name {
        case "shutdown": arguments.contains("-r") ? .restart : arguments.contains("-h") ? .shutDown : nil
        case "reboot": .restart
        case "halt", "poweroff": .shutDown
        case "launchctl": launchctlChange
        case "killall", "pkill": arguments.contains("loginwindow") ? .logOut : nil
        case "osascript": appleScriptChange
        default: nil
        }
    }

    private var launchctlChange: MacChange? {
        switch arguments.first {
        case "reboot": arguments.contains("halt") ? .shutDown : .restart
        // Without a service behind it everything of the person ends.
        case "bootout": arguments.dropFirst().first?.split(separator: "/").count == 2 ? .logOut : nil
        default: nil
        }
    }

    private var appleScriptChange: MacChange? {
        guard ["system events", "finder", "loginwindow"].contains(where: text.contains) else { return nil }
        if text.contains("restart") || text.contains("aevtrrst") { return .restart }
        if text.contains("shut down") || text.contains("aevtrsdn") { return .shutDown }
        return ["log out", "aevtlogo", "aevtrlgo"].contains(where: text.contains) ? .logOut : nil
    }

    private var text: String { arguments.joined(separator: " ").lowercased() }

    /// The commands in `sh -c "..."`.
    private var shellText: String? {
        guard Self.shells.contains(name), let index = arguments.firstIndex(where: { $0.hasPrefix("-") && !$0.hasPrefix("--") && $0.hasSuffix("c") }) else { return nil }
        return arguments.indices.contains(index + 1) ? arguments[index + 1] : nil
    }

    // MARK: - Scripts

    private static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "ksh", "fish", "tcsh", "csh"]
    private static let interpreters: Set<String> = ["python", "python3", "perl", "ruby", "node", "php", "osascript"]
    private static let readers: Set<String> = ["eval", "source", "."]
    private static let input: Set<String> = ["-", "/dev/stdin", "/dev/fd/0"]

    var isDownload: Bool { ["curl", "wget"].contains(name) }
    private var isInterpreter: Bool { Self.interpreters.contains(String(name.prefix { !$0.isNumber && $0 != "." })) || Self.interpreters.contains(name) }
    /// What it is given besides options.
    private var plainArguments: [String] { arguments.filter { !$0.hasPrefix("-") || $0 == "-" } }

    /// Whether what comes through the pipe is run, and not only read: `| sh`, `| bash -s -- --yes`, `| python3 -`.
    var runsItsInput: Bool {
        if Self.readers.contains(name) { return arguments.first.map(Self.input.contains) ?? false }
        let options = arguments.filter { $0.hasPrefix("-") && $0 != "-" }
        if Self.shells.contains(name) {
            guard shellText == nil else { return false }
            return options.contains("-s") || plainArguments.first.map(Self.input.contains) ?? true
        }
        guard isInterpreter, !options.contains(where: { ["-c", "-m", "-e", "-r", "-p", "-n"].contains($0.prefix(2)) }) else { return false }
        return plainArguments.first.map(Self.input.contains) ?? true
    }

    /// Whether its program is what a download prints: `bash -c "$(curl ...)"`, `python3 <(curl ...)`.
    var runsDownloadedText: Bool {
        guard Self.readers.contains(name) || Self.shells.contains(name) || isInterpreter, !arguments.contains("-m") else { return false }
        return (Self.readers.contains(name) ? arguments[...] : plainArguments.prefix(1)).contains(where: Self.downloads)
    }

    private static func downloads(_ word: String) -> Bool {
        let openings = ["$(", "<(", "=(", "`"]
        guard let start = openings.compactMap({ word.range(of: $0)?.upperBound }).min() else { return false }
        return ShellCommands(String(word[start...])).pipes.joined().contains { ShellProgram($0)?.isDownload == true }
    }

    /// Whether it starts one of these files, by itself or with a shell.
    func runs(oneOf files: Set<String>) -> Bool {
        if path.contains("/"), files.contains(name) { return true }
        guard Self.shells.contains(name) || Self.readers.contains(name) || isInterpreter, let file = plainArguments.first else { return false }
        return files.contains(Self.name(of: file))
    }

    /// Where a download goes: behind `-o`, `-O` and `>`, to `tee`, or to the name at the end of the address.
    var savedNames: [String] {
        let behind = zip(arguments, arguments.dropFirst()).filter { option, _ in option == "--output" || Self.isOutputOption(option) }.map(\.1)
        let given = name == "tee" ? plainArguments : isDownload ? plainArguments.filter { $0.contains("/") } : []
        return (outputs + behind + given).map { Self.name(of: String($0.prefix { !"?#".contains($0) })) }
    }

    /// "-o", "-fsSLo" and "-O".
    private static func isOutputOption(_ word: String) -> Bool { word.hasPrefix("-") && !word.hasPrefix("--") && word.last.map { "oO".contains($0) } ?? false }
}
