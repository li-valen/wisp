import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// A real Claude Code with Wisp's tools, against a Wisp in this process and an API that a script plays: no account, no key, no network. Only with
/// WISP_CLAUDE_CODE=<path of claude>, because it needs one that is installed. What it writes goes into the folder of the test, and `--bare` keeps it
/// away from the Keychain.
@MainActor
final class DoorRealClaudeTests: DoorAppCase {
    private struct Asked: Decodable {
        struct Result: Decodable {
            let failed: Bool
            let parts: [String]
        }

        /// Wisp's tools as they get to Claude, with what stands there about each.
        let tools: [String: String]
        /// What came back from all tools so far.
        let results: [Result]
    }

    private func run(_ claude: String, replies: [[String: Any]]) async throws -> (code: Int32, asked: [Asked]) {
        let fixtures = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let (api, output) = (Process(), Pipe())
        api.executableURL = URL(filePath: "/usr/bin/python3")
        api.arguments = [fixtures.appending(path: "tool-api").path, String(decoding: try JSONSerialization.data(withJSONObject: replies), as: UTF8.self)]
        api.standardOutput = output
        try api.run()
        addTeardownBlock { if api.isRunning { api.terminate() } }
        let port = await Self.line(of: output)
        let wisp = Bundle(for: Self.self).bundleURL.deletingLastPathComponent().appending(path: "Wisp").path
        let server: [String: Any] = ["command": wisp, "args": ["--mcp"], "env": [DoorAddress.folderKey: address.folder.path]]
        let program = Process()
        program.executableURL = URL(filePath: claude)
        program.arguments = [
            "--bare", "-p", "Ask Wisp what you see", "--strict-mcp-config", "--allowedTools", "mcp__wisp", "--mcp-config",
            String(decoding: try JSONSerialization.data(withJSONObject: ["mcpServers": ["wisp": server]]), as: UTF8.self),
        ]
        program.currentDirectoryURL = folder
        program.environment = [
            "HOME": folder.path, "CLAUDE_CONFIG_DIR": folder.appending(path: "claude").path, "PATH": "/usr/bin:/bin",
            "ANTHROPIC_BASE_URL": "http://127.0.0.1:\(port)", "ANTHROPIC_API_KEY": "made-up", "DISABLE_AUTOUPDATER": "1",
            "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1", "__CFBundleIdentifier": Self.terminal.bundleID,
        ]
        (program.standardInput, program.standardOutput, program.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
        try program.run()
        addTeardownBlock { if program.isRunning { program.terminate() } }
        await withCheckedContinuation { end in DispatchQueue.global().async { program.waitUntilExit(); end.resume() } }
        api.terminate()
        let lines = try output.fileHandleForReading.readToEnd() ?? Data()
        return (program.terminationStatus, try lines.split(separator: UInt8(ascii: "\n")).map { try JSONDecoder().decode(Asked.self, from: $0) })
    }

    private nonisolated static func line(of pipe: Pipe) async -> String {
        await withCheckedContinuation { waiter in
            DispatchQueue.global().async {
                var line = Data()
                while let next = try? pipe.fileHandleForReading.read(upToCount: 1), next != Data("\n".utf8) { line += next }
                waiter.resume(returning: String(decoding: line, as: UTF8.self))
            }
        }
    }

    func testARealClaudeCodeUsesTheTools() async throws {
        guard let claude = ProcessInfo.processInfo.environment["WISP_CLAUDE_CODE"] else { throw XCTSkip("Set WISP_CLAUDE_CODE to the path of claude") }
        answer("Sure.\n@do open \"Preview\"\n@do done \"It says 404.\"")
        saysYes = true
        let hands = NotedHands()
        let app = try openApp(hands, cues: NotedCues())
        let (code, asked) = try await run(claude, replies: [
            ["tool": "mcp__wisp__look", "input": [String: Any]()], ["tool": "mcp__wisp__steps", "input": ["lines": ["click e1", "key cmd+n"]]],
            ["tool": "mcp__wisp__do", "input": ["task": "Open the preview and tell me what it says"]],
            ["tool": "mcp__wisp__status", "input": [String: Any]()], ["text": "It says 404."],
        ])
        XCTAssertEqual(code, 0)
        XCTAssertEqual(asked.count, 5)
        XCTAssertEqual(Set(asked[0].tools.keys), ["mcp__wisp__do", "mcp__wisp__look", "mcp__wisp__status", "mcp__wisp__steps", "mcp__wisp__stop"])
        XCTAssertEqual(asked[0].tools["mcp__wisp__steps"]?.hasSuffix("Passwords are theirs to type."), true, "Nothing was cut off")
        let results = asked[4].results
        XCTAssertEqual(results.count, 4)
        XCTAssertEqual(results.map(\.failed), [false, false, false, false])
        XCTAssertEqual(results[0].parts.count { $0 == "image" }, 2, "The pictures get to Claude: \(results[0].parts)")
        XCTAssertTrue(results[1].parts[0].hasPrefix("All 2 steps are done."), results[1].parts[0])
        XCTAssertEqual(results[2].parts, ["Sure. It says 404.", "What Wisp did:\n1. open \"Preview\": done"])
        XCTAssertEqual(results[3].parts, results[2].parts)
        XCTAssertEqual(questions, ["For Claude Code: “Send” in Mail (Inbox) sends this. Go ahead?"])
        XCTAssertEqual(hands.performed.count, 3)
        XCTAssertEqual(app.door.lastVisit?.name, "Claude Code")
        await app.shutdown()
    }
}
