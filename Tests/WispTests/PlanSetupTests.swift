import Foundation
import WispCore
import XCTest
@testable import Wisp

final class PlanSetupTests: PlanTestCase {
    func testOnlyListedVariablesReachTheCommand() {
        let environment = PlanSetup.standard.environment(inheriting: [
            "HOME": "/Users/x", "USER": "x", "PATH": "/evil", "ANTHROPIC_API_KEY": "k", "ANTHROPIC_AUTH_TOKEN": "t",
            "ANTHROPIC_BASE_URL": "https://elsewhere", "CLAUDE_CODE_OAUTH_TOKEN": "t", "CLAUDE_CODE_USE_BEDROCK": "1",
            "CLAUDE_CONFIG_DIR": "/other", "ANTHROPIC_CONFIG_DIR": "/other", "ANTHROPIC_PROFILE": "work",
            "CLAUDE_CODE_SIMPLE": "1", "SOMETHING": "else",
        ])
        XCTAssertEqual(Set(environment.keys), [
            "HOME", "USER", "PATH", "CLAUDE_CONFIG_DIR", "ANTHROPIC_CONFIG_DIR", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC",
            "CLAUDE_CODE_DISABLE_CLAUDE_MDS", "CLAUDE_CODE_DISABLE_AUTO_MEMORY", "CLAUDE_CODE_MAX_RETRIES",
        ])
        XCTAssertEqual(environment["PATH"], "/usr/bin:/bin:/usr/sbin:/sbin")
        XCTAssertEqual(environment["CLAUDE_CONFIG_DIR"], PlanSetup.standard.configDirectory.path)
    }

    /// Claude Code prefers a Claude Console profile to the plan, bills that account, and does not say so.
    func testNoConsoleProfileIsWhereTheCommandLooksForOne() throws {
        let setup = try setup()
        try setup.createFolders()
        let place = try XCTUnwrap(setup.environment()["ANTHROPIC_CONFIG_DIR"])
        XCTAssertTrue(place.hasPrefix(setup.configDirectory.path + "/"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: place))
    }

    func testTheSignInCommandNamesExactlyTheFolderWispUses() {
        let path = NSHomeDirectory() + "/Library/Application Support/Wisp/claude"
        XCTAssertEqual(PlanSetup.standard.configDirectory.path, path)
        XCTAssertEqual(PlanSetup.standard.signInCommand, "CLAUDE_CONFIG_DIR='\(path)' claude auth login --claudeai")
    }

    func testTheWorkFolderIsOutsideTheHomeFolder() {
        XCTAssertFalse(PlanSetup.standard.workDirectory.path.hasPrefix(NSHomeDirectory()))
    }

    /// Runs the real command, signed out. Off unless asked for: `WISP_REAL_CLAUDE=1 swift test`.
    func testRealCommandSignedOut() async throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["WISP_REAL_CLAUDE"] == "1", "Set WISP_REAL_CLAUDE=1")
        let real = try setup(command: "/opt/homebrew/bin/claude")
        let status = await PlanClient.status(real)
        XCTAssertEqual(status, .signedOut)
        let client = PlanClient(setup: real)
        try await client.warm(model: .haiku, system: "S")
        for model in ClaudeModel.allCases {
            let outcome = await ask(client, "hi", model: model)
            XCTAssertEqual(outcome.planError, .signedOut)
            XCTAssertEqual(outcome.text, "")
        }
        await client.shutdown()
    }
}
