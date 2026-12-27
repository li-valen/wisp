import Foundation
import WispCore
import XCTest
@testable import Wisp

/// Cancelling, changing the model, forgetting, and leaving nothing behind.
final class PlanConversationTests: PlanTestCase {
    // MARK: Cancelling

    func testACancelledAnswerNeverReachesTheNextOneAndTheProcessStays() async throws {
        let client = PlanClient(setup: try setup())
        for prompt in ["slow", "late", "end-first"] {
            var old = try await askUntilFirstWord(client, prompt)
            await client.cancel()
            let next = await ask(client, "hello")
            XCTAssertEqual(next.pieces, ["Hel", "lo ", "there."], "after \(prompt)")
            do {
                while try await old.next() != nil {}
                XCTFail("A cancelled answer must say so")
            } catch {
                XCTAssertTrue(error is CancellationError)
            }
        }
        XCTAssertEqual(try launches().count, 1)
        await client.shutdown()
    }

    func testAProcessThatIgnoresTheCancelIsReplaced() async throws {
        let client = PlanClient(setup: try setup())
        _ = await ask(client, "hello")
        _ = try await askUntilFirstWord(client, "stubborn")
        await client.cancel()
        let next = await ask(client, "hello", history: Self.earlier)
        XCTAssertEqual(next.text, "Hello there.")
        XCTAssertEqual(try launches().count, 2)
        XCTAssertEqual(try questions().last?.count, 2, "The new process hears what was said")
        await client.shutdown()
    }

    func testANewQuestionCancelsTheOneInProgressAndOnlyTheNewestWaits() async throws {
        let client = PlanClient(setup: try setup())
        _ = try await askUntilFirstWord(client, "slow")
        let skipped = await client.ask(images: [], prompt: "whole", model: .opus, system: "S")
        let newest = await client.ask(images: [], prompt: "hello", model: .opus, system: "S")
        let skippedOutcome = await read(skipped)
        let newestOutcome = await read(newest)
        XCTAssertTrue(skippedOutcome.error is CancellationError)
        XCTAssertEqual(newestOutcome.text, "Hello there.")
        XCTAssertEqual(try questions().compactMap { $0.last as? String }, ["slow", "hello"])
        await client.shutdown()
    }

    /// What the app does when the shortcut is pressed again: drop the task that reads the answer, then ask anew.
    func testCancellingTheReadingTaskStopsItsAnswerAndNeverTheNextQuestion() async throws {
        let client = PlanClient(setup: try setup { $0.questionsPerProcess = 1000 })
        for round in 1...15 {
            let started = expectation(description: "first word \(round)")
            started.assertForOverFulfill = false
            let reader = Task {
                for try await _ in await client.ask(images: [], prompt: "slow", model: .opus, system: "S") { started.fulfill() }
            }
            await fulfillment(of: [started], timeout: 5)
            reader.cancel()
            let next = await ask(client, "hello")
            XCTAssertEqual(next.text, "Hello there.", "round \(round)")
            XCTAssertNil(next.error, "round \(round)")
        }
        XCTAssertEqual(try launches().count, 1, "A cancel must not cost the process")
        await client.shutdown()
    }

    func testAQuestionCancelledOnItsWayDoesNotPushOutTheNewerOne() async throws {
        let client = PlanClient(setup: try setup())
        let newer = await client.ask(images: [], prompt: "hello", model: .opus, system: "S")
        let late = Task {
            while !Task.isCancelled { await Task.yield() }
            return try await client.ask(ScreenQuestion(prompt: "slow", images: [], history: [], model: .opus, system: "S"))
        }
        late.cancel()
        do {
            _ = try await late.value
            XCTFail("It must not be asked")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        let outcome = await read(newer)
        XCTAssertEqual(outcome.text, "Hello there.")
        await client.shutdown()
    }

    func testCancelWithNothingToCancelIsHarmless() async throws {
        let client = PlanClient(setup: try setup())
        await client.cancel()
        try await client.warm(model: .opus, system: "S")
        await client.cancel()
        let outcome = await ask(client, "hello")
        XCTAssertEqual(outcome.text, "Hello there.")
        await client.shutdown()
    }

    // MARK: Changing and forgetting

    func testANewModelOrSystemPromptGetsANewProcessWithTheConversation() async throws {
        let client = PlanClient(setup: try setup())
        _ = await ask(client, "hello")
        _ = await ask(client, "hello", history: Self.earlier, model: .haiku)
        _ = await ask(client, "hello", history: Self.earlier, model: .haiku, system: "T")
        let arguments = try launches().compactMap { $0.entry["args"] as? [String] }
        XCTAssertEqual(arguments, [
            PlanCommand.arguments(model: .opus, system: "S"),
            PlanCommand.arguments(model: .haiku, system: "S"),
            PlanCommand.arguments(model: .haiku, system: "T"),
        ])
        XCTAssertEqual(try questions().map(\.count), [1, 2, 2])
        await client.shutdown()
    }

    func testChangingTheModelMidAnswerDoesNotWaitForTheOldOne() async throws {
        let client = PlanClient(setup: try setup { $0.windDown = .seconds(30) })
        _ = try await askUntilFirstWord(client, "stubborn")
        let next = await ask(client, "hello", model: .sonnet)
        XCTAssertEqual(next.text, "Hello there.")
        await client.shutdown()
    }

    func testResetForgetsTheConversation() async throws {
        let client = PlanClient(setup: try setup())
        _ = await ask(client, "hello")
        await client.resetConversation()
        let next = await ask(client, "hello")
        XCTAssertEqual(next.text, "Hello there.")
        XCTAssertEqual(try launches().count, 2)
        XCTAssertEqual(try questions().map(\.count), [1, 1])
        await client.shutdown()
    }

    func testAFullProcessIsRenewedAndOnlyThenHearsTheConversationAgain() async throws {
        let client = PlanClient(setup: try setup { $0.questionsPerProcess = 3 })
        _ = await ask(client, "hello")
        for _ in 2...5 { _ = await ask(client, "hello", history: Self.earlier) }
        XCTAssertEqual(try launches().count, 2)
        XCTAssertEqual(try questions().map(\.count), [1, 1, 1, 2, 1])
        await client.shutdown()
    }

    /// While Claude works on the Mac, each look at the screen is a question to the same process.
    func testAnAnswerWithManyLooksStaysWithTheProcessThatKnowsItsPictures() async throws {
        let client = PlanClient(setup: try setup { $0.questionsPerProcess = 2 })
        for isFollowUp in [false, false, true, true, true] {
            let question = ScreenQuestion(prompt: "hello", images: [], history: Self.earlier, model: .haiku, isFollowUp: isFollowUp, system: "S")
            _ = await read(try await client.ask(question))
        }
        XCTAssertEqual(try launches().count, 1)
        XCTAssertEqual(try questions().map(\.count), [2, 1, 1, 1, 1], "only a new process hears the conversation")
        await client.answerEnded()
        try await eventually("a new one is ready for the next question") { try launches().count == 2 }
        _ = await ask(client, "hello", history: Self.earlier, model: .haiku)
        XCTAssertEqual(try launches().count, 2)
        XCTAssertEqual(try questions().last?.count, 2)
        await client.shutdown()
    }

    func testAProcessWithTooManyPicturesMakesWayAsWell() async throws {
        let client = PlanClient(setup: try setup { ($0.questionsPerProcess, $0.turnsPerProcess) = (9, 2) })
        for isFollowUp in [false, true, true, false] {
            let question = ScreenQuestion(prompt: "hello", images: [], history: [], model: .haiku, isFollowUp: isFollowUp, system: "S")
            _ = await read(try await client.ask(question))
        }
        XCTAssertEqual(try launches().count, 2, "but not within an answer")
        await client.shutdown()
    }

    /// Claude Code keeps every page that was read, and would otherwise run out of room after a few of them.
    func testLongPagesMakeAProcessFullSooner() async throws {
        let client = PlanClient(setup: try setup { ($0.questionsPerProcess, $0.turnsPerProcess, $0.promptBytesPerTurn) = (9, 3, 2) })
        for _ in 0..<2 { _ = await ask(client, "hello") }
        XCTAssertEqual(try launches().count, 2, "\"hello\" counts as three")
        await client.shutdown()
    }

    func testTheKeysGoingDownGetsANewProcessReadyWhenTheOldOneIsFull() async throws {
        let client = PlanClient(setup: try setup { $0.questionsPerProcess = 1 })
        _ = await ask(client, "hello")
        try await client.warm(model: .opus, system: "S")
        try await eventually("a new one") { try launches().count == 2 }
        await client.shutdown()
    }

    // MARK: Leaving nothing behind

    func testShutdownEndsEvenAStubbornProcessBeforeItReturns() async throws {
        try setMode("keep-running")
        let client = PlanClient(setup: try setup())
        _ = try await askUntilFirstWord(client, "stubborn")
        _ = await read(client.ask(images: [], prompt: "hello", model: .haiku, system: "S"))
        let hung = await client.ask(images: [], prompt: "hard-hang", model: .haiku, system: "S")
        try await eventually("the last question arrived") { try questions().count == 3 }
        await client.shutdown()
        XCTAssertEqual(try launches().filter { isAlive($0.pid) }.count, 0)
        let outcome = await read(hung)
        XCTAssertTrue(outcome.error is CancellationError)
    }

    func testAnswersWorkAgainAfterShutdown() async throws {
        let client = PlanClient(setup: try setup())
        _ = await ask(client, "hello")
        await client.shutdown()
        let next = await ask(client, "hello")
        XCTAssertEqual(next.text, "Hello there.")
        await client.shutdown()
    }

    func testDroppingTheClientEndsItsProcessAndItsAnswers() async throws {
        var client: PlanClient? = PlanClient(setup: try setup())
        let slow = await client?.ask(images: [], prompt: "stubborn", model: .opus, system: "S")
        try await eventually("the question arrived") { try questions().count == 1 }
        let next = await client?.ask(images: [], prompt: "hello", model: .opus, system: "S")
        let pid = try XCTUnwrap(try launches().first).pid
        client = nil
        for stream in [try XCTUnwrap(slow), try XCTUnwrap(next)] {
            let outcome = await read(stream)
            XCTAssertTrue(outcome.error is CancellationError)
        }
        try await eventually("the process ended") { !isAlive(pid) }
    }

    func testDroppingTheClientMidAnswerEndsTheAnswer() async throws {
        var client: PlanClient? = PlanClient(setup: try setup())
        let hung = await client?.ask(images: [], prompt: "hang", model: .opus, system: "S")
        try await eventually("the question arrived") { try questions().count == 1 }
        client = nil
        let outcome = await read(try XCTUnwrap(hung))
        XCTAssertTrue(outcome.error is CancellationError)
        let pid = try XCTUnwrap(try launches().first).pid
        try await eventually("the process ended") { !isAlive(pid) }
    }

    func testOutputNobodyReadsIsCutOffInsteadOfPilingUp() async throws {
        let process = try PlanProcess(setup: try setup(), arguments: [])
        process.send(try PlanInput.turn(images: [], prompt: "flood"))
        await process.waitForExit()
        var bytes = 0
        for await line in process.lines { bytes += line.count }
        XCTAssertGreaterThan(bytes, 0)
        XCTAssertLessThanOrEqual(bytes, 16 * 1024 * 1024)
    }

    func testManyRestartsLeakNoFileDescriptors() async throws {
        let client = PlanClient(setup: try setup())
        func openFiles() throws -> Int { try FileManager.default.contentsOfDirectory(atPath: "/dev/fd").count }
        _ = await ask(client, "hello")
        await client.shutdown()
        let before = try openFiles()
        for _ in 1...15 {
            _ = await ask(client, "crash")
            _ = await ask(client, "hello")
            await client.shutdown()
        }
        try await eventually("the pipes closed") { try openFiles() <= before + 1 }
    }
}
