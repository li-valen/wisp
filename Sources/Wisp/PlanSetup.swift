import Foundation

/// Where the official `claude` command lives and the private surroundings Wisp runs it in.
struct PlanSetup: Sendable {
    struct Limits: Sendable {
        /// Longest silence while an answer is due, then longest whole answer. Same as the API connection.
        var silence: Duration = .seconds(60)
        var answer: Duration = .seconds(300)
        /// How long a cancelled answer may take to wind down before the process is replaced.
        var windDown: Duration = .seconds(1)
        /// Time between asking a process to quit and forcing it.
        var quit: Duration = .seconds(1)
        var status: Duration = .seconds(10)
        /// Every question adds screenshots to the process's memory of the conversation, so it is renewed now and then.
        var questionsPerProcess = 10
        /// The same for an answer that took many looks at the screen.
        var turnsPerProcess = 30
        /// A web page can be as long as several pictures, so it counts as several looks.
        var promptBytesPerTurn = 10_000
        var replyBytes = 1024 * 1024
    }

    let commandCandidates: [URL]
    /// Claude Code ties its sign-in to this exact path, so it must match the path in `signInCommand`.
    let configDirectory: URL
    /// Outside the home folder: Claude Code also looks for instructions in every folder above this one.
    let workDirectory: URL
    var limits = Limits()

    static let standard = PlanSetup(
        commandCandidates: [
            URL(filePath: "/opt/homebrew/bin/claude"),
            URL(filePath: "/usr/local/bin/claude"),
            URL.homeDirectory.appending(path: ".local/bin/claude"),
        ],
        configDirectory: URL.applicationSupportDirectory.appending(path: "Wisp/claude", directoryHint: .notDirectory),
        workDirectory: URL.temporaryDirectory.appending(path: "com.valen.wisp.empty", directoryHint: .notDirectory)
    )

    /// The installed command, or nil. Looked up each time, so installing it needs no restart.
    var command: URL? {
        commandCandidates.first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    /// What the user runs once in Terminal. Wisp never signs in for them.
    var signInCommand: String {
        "CLAUDE_CONFIG_DIR=\(Self.shellQuoted(configDirectory.path)) claude auth login --claudeai"
    }

    func createFolders() throws {
        for folder in [configDirectory, workDirectory] {
            try FileManager.default.createDirectory(
                at: folder,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
    }

    /// Built from a short list instead of copied, so no API key, token, other server address or Claude setting that Wisp
    /// happened to inherit can reach the command and move the bill or the traffic elsewhere.
    func environment(inheriting current: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        let kept = current.filter { Self.inheritedNames.contains($0.key) }
        let folders = [
            "CLAUDE_CONFIG_DIR": configDirectory.path,
            // Claude Code also looks for Claude Console profiles, by default in ~/.config/anthropic, and prefers them to the
            // plan. They bill another account, and it would not say so. This folder is never created, so it finds none.
            "ANTHROPIC_CONFIG_DIR": configDirectory.appending(path: "no-profiles").path,
        ]
        return kept.merging(Self.fixedValues) { $1 }.merging(folders) { $1 }
    }

    private static let inheritedNames: Set<String> = [
        "HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "LC_ALL",
        "HTTP_PROXY", "HTTPS_PROXY", "NO_PROXY", "http_proxy", "https_proxy", "no_proxy",
    ]

    private static let fixedValues = [
        "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
        // No telemetry, error reports or self-updates.
        "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
        // No CLAUDE.md, rules or memory files from anywhere.
        "CLAUDE_CODE_DISABLE_CLAUDE_MDS": "1",
        "CLAUDE_CODE_DISABLE_AUTO_MEMORY": "1",
        // The default of 10 would leave the user in silence for minutes when Claude is busy.
        "CLAUDE_CODE_MAX_RETRIES": "2",
    ]

    private static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
