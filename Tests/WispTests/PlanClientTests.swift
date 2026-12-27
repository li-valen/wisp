import Foundation
import WispCore
import XCTest
@testable import Wisp

final class PlanClientTests: PlanTestCase {
    // MARK: Answers

    func testAnswerIsStreamedPieceByPieceAndOneProcessServesEveryQuestion() async throws {
        let client = PlanClient(setup: try setup())
        let first = await ask(client, "hello")
        let second = await ask(client, "hello", history: Self.earlier)
        XCTAssertEqual(first.pieces, ["Hel", "lo ", "there."])
        XCTAssertNil(first.error)
        XCTAssertEqual(second.text, "Hello there.")
        XCTAssertEqual(try launches().count, 1)
        XCTAssertEqual(try questions().map(\.count), [1, 1], "The process already knows the conversation")
        await client.shutdown()
    }

    func testCharactersCutInHalfByThePipeArriveWhole() async throws {
        let client = PlanClient(setup: try setup())
        let outcome = await ask(client, "chopped")
        XCTAssertEqual(outcome.text, "Héllo 👋 line\u{2028}two")
        await client.shutdown()
    }

    func testUnknownEventsThinkingAndStrayTextAreSkipped() async throws {
        let client = PlanClient(setup: try setup())
        let outcome = await ask(client, "strange")
        XCTAssertEqual(outcome.text, "Fine.")
        XCTAssertNil(outcome.error)
        await client.shutdown()
    }

    func testAnswerThatWasNeverStreamedStillArrives() async throws {
        let client = PlanClient(setup: try setup())
        let outcome = await ask(client, "whole")
        XCTAssertEqual(outcome.pieces, ["All at once."])
        await client.shutdown()
    }

    /// The result only repeats the last block.
    func testAnAnswerInTwoBlocksIsComplete() async throws {
        let client = PlanClient(setup: try setup())
        let outcome = await ask(client, "two-blocks")
        XCTAssertEqual(outcome.text, "One. Two.")
        XCTAssertNil(outcome.error)
        await client.shutdown()
    }

    func testLargeImagesArriveWholeAndAFloodOfErrorOutputDoesNotBlock() async throws {
        let client = PlanClient(setup: try setup())
        let image = ScreenImage(jpeg: Data(count: 3_000_000), label: "Screen 1", size: PixelSize(width: 10, height: 20))
        let outcome = await read(client.ask(images: [image, image], prompt: "noisy", model: .opus, system: "S"))
        XCTAssertEqual(outcome.text, "Still here.")
        let question = try XCTUnwrap(try questions().first)
        XCTAssertEqual((question[0] as? [String: Any])?["image"] as? Int, 4_000_000)
        XCTAssertEqual(question[1] as? String, "Screen 1: 10 x 20 pixels")
        await client.shutdown()
    }

    // MARK: Starting

    func testWarmStartsTheProcessThatThenAnswers() async throws {
        let client = PlanClient(setup: try setup())
        try await client.warm(model: .opus, system: "S")
        try await client.warm(model: .opus, system: "S")
        try await eventually("the process started") { try launches().count == 1 }
        let outcome = await ask(client, "hello")
        XCTAssertEqual(outcome.text, "Hello there.")
        XCTAssertEqual(try launches().count, 1)
        await client.shutdown()
    }

    func testTheCommandRunsInItsOwnEmptySurroundings() async throws {
        setenv("ANTHROPIC_API_KEY", "test-value", 1)
        setenv("ANTHROPIC_AUTH_TOKEN", "test-value", 1)
        defer { unsetenv("ANTHROPIC_API_KEY"); unsetenv("ANTHROPIC_AUTH_TOKEN") }
        let client = PlanClient(setup: try setup())
        _ = await ask(client, "hello")
        let entry = try XCTUnwrap(try launches().first).entry
        XCTAssertEqual(entry["args"] as? [String], PlanCommand.arguments(model: .opus, system: "S"))
        XCTAssertEqual(entry["cwd_files"] as? [String], [])
        XCTAssertEqual((entry["cwd"] as? String).map { URL(filePath: $0).lastPathComponent }, "work")
        let names = try XCTUnwrap(entry["env"] as? [String])
        XCTAssertTrue(names.contains("CLAUDE_CONFIG_DIR"))
        XCTAssertEqual(names.filter { $0.hasPrefix("ANTHROPIC") }, ["ANTHROPIC_CONFIG_DIR"])
        await client.shutdown()
    }

    func testAMissingCommandIsReported() async throws {
        let missing = PlanClient(setup: try setup(command: "/nowhere/else"))
        let outcome = await ask(missing, "hello")
        XCTAssertEqual(outcome.planError, .missingCLI)
        do {
            try await missing.warm(model: .opus, system: "S")
            XCTFail("warm must report it too")
        } catch {
            XCTAssertEqual(error as? PlanError, .missingCLI)
        }
    }

    func testACommandThatCannotBeStartedIsReported() async throws {
        let broken = folder.appending(path: "broken")
        try Data("#!/nowhere/interpreter\n".utf8).write(to: broken)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: broken.path)
        let outcome = await ask(PlanClient(setup: try setup(command: broken.path)), "hello")
        XCTAssertNotNil(outcome.planError)

        try FileManager.default.removeItem(at: folder.appending(path: "work"))
        try Data().write(to: folder.appending(path: "work"))
        let blocked = await ask(PlanClient(setup: try setup()), "hello")
        guard case .other = blocked.planError else { return XCTFail("A folder problem must be reported") }
    }

    // MARK: Failures

    /// The process would send a question that failed again, pictures included, so the next one gets a process that never
    /// heard of it.
    func testFailuresGetTheirOwnReasonAndTheNextQuestionStartsFresh() async throws {
        let client = PlanClient(setup: try setup())
        let cases: [(String, PlanError)] = [
            ("signed-out", .signedOut), ("overloaded", .overloaded), ("limit-undated", .usageLimit(resetsAt: nil)),
            ("other", .other("No such model")), ("refused", .refused), ("empty", .emptyReply),
            ("api-key", .billsAPIKey), ("garbled", .other("Part of the reply could not be read.")),
        ]
        for (prompt, expected) in cases {
            let failed = await ask(client, prompt)
            XCTAssertEqual(failed.planError, expected, prompt)
            XCTAssertEqual(failed.text, "", prompt)
            let processes = try launches().count
            let next = await ask(client, "hello")
            XCTAssertEqual(next.text, "Hello there.", "after \(prompt)")
            XCTAssertEqual(try launches().count, processes + 1, "after \(prompt)")
        }
        await client.shutdown()
    }

    // MARK: Lost connections

    func testAnAnswerThatStartsOverIsCutOffInsteadOfSpokenTwice() async throws {
        let client = PlanClient(setup: try setup())
        for prompt in ["starts-over", "other-unstreamed"] {
            let outcome = await ask(client, prompt)
            XCTAssertEqual(outcome.text, "Open File. Then ", prompt)
            XCTAssertEqual(outcome.planError, .other("The connection was lost."), prompt)
            let next = await ask(client, "hello")
            XCTAssertEqual(next.text, "Hello there.", "after \(prompt)")
        }
        XCTAssertEqual(try launches().count, 3)
        await client.shutdown()
    }

    func testTheRestOfAnAnswerCanComeWithoutStreaming() async throws {
        let client = PlanClient(setup: try setup())
        let outcome = await ask(client, "rest-unstreamed")
        XCTAssertEqual(outcome.pieces, ["Open File. ", "Then ", "click Export."])
        XCTAssertNil(outcome.error)
        await client.shutdown()
    }

    func testUsageLimitSaysWhenItResetsEvenIfTheTimeCameEarlier() async throws {
        let client = PlanClient(setup: try setup())
        let expected = PlanError.usageLimit(resetsAt: Date(timeIntervalSince1970: 4_102_444_800))
        let first = await ask(client, "limit")
        let second = await ask(client, "limit-undated")
        XCTAssertEqual(first.planError, expected)
        XCTAssertEqual(second.planError, expected)
        await client.shutdown()
    }

    func testSignedOutProcessIsReplacedSoANewSignInIsPickedUp() async throws {
        let client = PlanClient(setup: try setup())
        _ = await ask(client, "signed-out")
        _ = await ask(client, "hello")
        XCTAssertEqual(try launches().count, 2)
        await client.shutdown()
    }

    func testADeclinedQuestionIsNotKeptInTheProcess() async throws {
        let client = PlanClient(setup: try setup())
        let declined = await ask(client, "refused")
        XCTAssertEqual(declined.planError, .refused)
        _ = await ask(client, "hello")
        XCTAssertEqual(try launches().count, 2)
        XCTAssertEqual(try questions().last?.count, 1)
        await client.shutdown()
    }

    func testCrashInTheMiddleIsReportedAndTheNextProcessHearsTheConversation() async throws {
        let client = PlanClient(setup: try setup())
        _ = await ask(client, "hello")
        let crashed = await ask(client, "crash")
        XCTAssertEqual(crashed.text, "Half an ")
        XCTAssertEqual(crashed.planError, .stopped)
        let next = await ask(client, "hello", history: Self.earlier)
        XCTAssertEqual(next.text, "Hello there.")
        let last = try XCTUnwrap(try questions().last as? [String])
        XCTAssertEqual(last, ["Earlier in this conversation, already answered:\n\nUser: hello\nYou: Hello there.", "hello"])
        await client.shutdown()
    }

    func testCrashBeforeTheFirstWordIsRetriedOnceOnly() async throws {
        let client = PlanClient(setup: try setup())
        let recovered = await ask(client, "crash-once")
        XCTAssertEqual(recovered.text, "Recovered.")
        XCTAssertNil(recovered.error)
        let before = try launches().count
        let hopeless = await ask(client, "crash-always")
        XCTAssertEqual(hopeless.planError, .stopped)
        XCTAssertEqual(try launches().count, before + 1)
        await client.shutdown()
    }

    func testProcessThatDiedWhileIdleIsReplacedUnnoticed() async throws {
        let client = PlanClient(setup: try setup())
        _ = await ask(client, "hello")
        let pid = try XCTUnwrap(try launches().first).pid
        kill(pid, SIGKILL)
        try await eventually("the exit status was collected") { !isAlive(pid) }
        let next = await ask(client, "hello")
        XCTAssertEqual(next.text, "Hello there.")
        await client.shutdown()
    }

    func testHangTimesOutAndTheNextQuestionWorks() async throws {
        let client = PlanClient(setup: try setup { $0.silence = .milliseconds(500) })
        for prompt in ["hang", "hard-hang"] {
            let outcome = await ask(client, prompt)
            XCTAssertEqual(outcome.planError, .timedOut)
        }
        let next = await ask(client, "hello")
        XCTAssertEqual(next.text, "Hello there.")
        await client.shutdown()
    }

    func testAnAnswerThatNeverStopsRunsIntoTheTotalLimit() async throws {
        let client = PlanClient(setup: try setup { $0.answer = .milliseconds(500) })
        let outcome = await ask(client, "stubborn")
        XCTAssertEqual(outcome.planError, .timedOut)
        XCTAssertFalse(outcome.text.isEmpty)
        await client.shutdown()
    }

    func testACommandThatNeverReadsCannotBlockWisp() async throws {
        try setMode("deaf")
        let client = PlanClient(setup: try setup { $0.silence = .milliseconds(500) })
        let image = ScreenImage(jpeg: Data(count: 3_000_000), label: "Screen 1", size: PixelSize(width: 1, height: 1))
        let outcome = await read(client.ask(images: [image], prompt: "hello", model: .opus, system: "S"))
        XCTAssertEqual(outcome.planError, .timedOut)
        await client.shutdown()
    }

    func testEndlessOutputIsCutOff() async throws {
        let client = PlanClient(setup: try setup())
        let line = await ask(client, "endless-line")
        XCTAssertEqual(line.planError, .stopped)
        let answer = await ask(client, "endless-answer")
        XCTAssertEqual(answer.planError, .other("It was too long."))
        XCTAssertLessThanOrEqual(answer.text.utf8.count, 1024 * 1024)
        await client.shutdown()
    }

    // MARK: Sign-in check

    func testStatus() async throws {
        let auth = config.appending(path: "auth.json")
        func status(_ json: String) async throws -> PlanStatus {
            try Data(json.utf8).write(to: auth)
            return await PlanClient.status(try setup())
        }
        let ready = try await status("{\n  \"loggedIn\": true,\n  \"authMethod\": \"claude.ai\"\n}")
        let signedOut = try await status(#"{"loggedIn": false, "authMethod": "none"}"#)
        let garbage = try await status("oops")
        let missing = await PlanClient.status(try setup(command: "/nowhere/else"))
        XCTAssertEqual(ready, .ready)
        XCTAssertEqual(signedOut, .signedOut)
        XCTAssertEqual(missing, .missingCLI)
        guard case .unknown = garbage else { return XCTFail("Garbage is not an answer") }
        XCTAssertEqual(try launches().first?.entry["args"] as? [String], ["auth", "status", "--json"])
    }

    func testCancellingTheCheckEndsTheCommand() async throws {
        try setMode("hang")
        let setup = try setup { $0.status = .seconds(60) }
        let check = Task { await PlanClient.status(setup) }
        try await eventually("the command started") { try launches().count == 1 }
        let cancelled = ContinuousClock.now
        check.cancel()
        _ = await check.value
        XCTAssertLessThan(cancelled.duration(to: .now), .seconds(5))
        XCTAssertFalse(isAlive(try XCTUnwrap(try launches().first).pid))
    }

    func testStatusGivesUpOnAHangingCommand() async throws {
        try setMode("hang")
        let status = await PlanClient.status(try setup { $0.status = .milliseconds(300) })
        guard case .unknown = status else { return XCTFail("A hang is not an answer") }
    }
}
