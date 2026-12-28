import XCTest

/// `scripts/build.sh --install` replaces the app, so it must see that one is running, whatever Claude Code has started beside it.
final class BuildScriptTests: XCTestCase {
    /// The function of the script, with a made-up list of processes: 1 is the app, 2 to 4 are what Claude Code and Terminal started, 5 has just ended.
    private func isRunning(_ processes: Int...) throws -> Bool {
        let package = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let script = try String(contentsOf: package.appending(path: "scripts/build.sh"), encoding: .utf8)
        let start = try XCTUnwrap(script.range(of: "\nis_running() {")), end = try XCTUnwrap(script[start.upperBound...].range(of: "\n}\n"))
        let bash = Process(), output = Pipe()
        bash.executableURL = URL(filePath: "/bin/bash")
        bash.arguments = ["-c", """
        set -euo pipefail
        APP_NAME=Wisp
        pgrep() { printf '%s\\n' \(processes.map(String.init).joined(separator: " ")); }
        ps() {
          sleep 0.02
          case "${!#}" in
            1) echo "/Applications/Wisp.app/Contents/MacOS/Wisp" ;;
            2 | 3) echo "/Applications/Wisp.app/Contents/MacOS/Wisp --mcp" ;;
            4) echo "/Applications/Wisp.app/Contents/MacOS/Wisp --do open Notes" ;;
            *) return 1 ;;
          esac
        }
        \(script[start.lowerBound ..< end.upperBound])
        if is_running; then echo yes; else echo no; fi
        """]
        bash.standardOutput = output
        try bash.run()
        let words = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        bash.waitUntilExit()
        XCTAssertEqual(bash.terminationStatus, 0)
        return words == "yes\n"
    }

    func testTheAppCountsAndWhatClaudeCodeHasStartedDoesNot() throws {
        XCTAssertTrue(try isRunning(1))
        XCTAssertTrue(try isRunning(1, 2), "Wisp was opened first, which is the usual order")
        XCTAssertTrue(try isRunning(1, 2, 3, 4))
        XCTAssertTrue(try isRunning(2, 3, 1))
        XCTAssertTrue(try isRunning(1, 5), "One that has just ended says nothing about the app")
        XCTAssertFalse(try isRunning(2, 3, 4))
        XCTAssertFalse(try isRunning(5))
        XCTAssertFalse(try isRunning())
    }
}
