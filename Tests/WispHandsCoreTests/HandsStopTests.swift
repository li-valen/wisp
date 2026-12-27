import CoreGraphics
import XCTest
@testable import WispHandsCore

/// Everything that ends a task early. Whatever happens, nothing may be left down, listening or able to act.
@MainActor
final class HandsStopTests: XCTestCase {
    private struct Offline: Error, Equatable {}

    private let kit = LoopKit()
    private let hold = KeyChord(.character("a"))

    /// Presses a key and never lets go of it.
    private func holdingHands(_ kit: LoopKit) -> ScriptedHands {
        ScriptedHands(log: kit.log) { [hold] _, _, gate in
            try gate.post(.keyDown(hold))
            try await Task.sleep(for: .seconds(60))
        }
    }

    private func assertAllOff(_ kit: LoopKit, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNil(kit.watcher.onStop, file: file, line: line)
        XCTAssertEqual(kit.log.all.last { $0.hasSuffix("settling") }, "end settling", file: file, line: line)
    }

    func testStopLetsGoAtOnceAndEndsTheTask() async throws {
        let (kit, hold) = (kit, hold)
        let brain = ScriptedBrain(["Now.\n@do key a\n@do key b\nThere.\n@do done \"Ready.\""])
        let loop = kit.loop(brain, hands: holdingHands(kit))
        let running = Task { try await loop.run() }
        await waitUntil("the key going down") { kit.poster.events == [.keyDown(hold)] }
        loop.stop(.talkShortcut)
        XCTAssertEqual(kit.poster.events, [.keyDown(hold), .keyUp(hold)])
        let outcome = try await running.value
        XCTAssertEqual(outcome, .stopped(.talkShortcut))
        XCTAssertEqual(kit.performed.count, 1)
        XCTAssertFalse(kit.stage.heard.contains("Ready."))
        assertAllOff(kit)
    }

    func testTheWatcherStopsTheTask() async throws {
        let kit = kit
        let loop = kit.loop(ScriptedBrain(["@do key a\n"]), hands: holdingHands(kit))
        let running = Task { try await loop.run() }
        await waitUntil("the key going down") { !kit.poster.events.isEmpty }
        kit.watcher.onStop?(.escape)
        let outcome = try await running.value
        XCTAssertEqual(outcome, .stopped(.escape))
        assertAllOff(kit)
    }

    func testNothingMoreIsSpokenAfterAStop() async throws {
        let kit = kit
        let brain = StreamingBrain(log: kit.log) { _, write in
            write("One.\n")
            try await Task.sleep(for: .seconds(60))
        }
        let loop = kit.loop(brain)
        let running = Task { try await loop.run() }
        await waitUntil("the first words") { kit.stage.heard == "One.\n" }
        loop.stop(.app)
        let outcome = try await running.value
        XCTAssertEqual(outcome, .stopped(.app))
        XCTAssertEqual(kit.stage.heard, "One.\n")
        XCTAssertTrue(kit.log.all.contains("reply cut"))
    }

    func testWhatHadAlreadyArrivedIsDroppedByAStop() async throws {
        let stage = ScriptedStage()
        let loop = kit.loop(ScriptedBrain(["One.\nTwo.\n@do key a\n"], pieceLength: 5), stage: stage)
        stage.onHear = { _ in loop.stop(.escape) }
        let outcome = try await loop.run()
        XCTAssertEqual(outcome, .stopped(.escape))
        XCTAssertEqual(stage.heard.prefix(5), "One.\n")
        XCTAssertFalse(stage.heard.contains("Two"))
        XCTAssertEqual(kit.performed, [])
    }

    func testAKeyThatCannotBeLetGoIsReported() async throws {
        let kit = LoopKit(poster: RecordingPoster(refusing: { if case .keyUp = $0 { return true } else { return false } }))
        let loop = kit.loop(ScriptedBrain(["@do key a\n"]), hands: holdingHands(kit))
        let running = Task { try await loop.run() }
        await waitUntil("the key going down") { !kit.poster.events.isEmpty }
        loop.stop(.escape)
        await assertThrows(RecordingPoster.Refused()) { try await running.value }
        assertAllOff(kit)
    }

    func testCancellingTheCallerIsNotAnOutcome() async throws {
        let (kit, hold) = (kit, hold)
        let loop = kit.loop(ScriptedBrain(["@do key a\n"]), hands: holdingHands(kit))
        let running = Task { try await loop.run() }
        await waitUntil("the key going down") { !kit.poster.events.isEmpty }
        running.cancel()
        XCTAssertEqual(kit.poster.events, [.keyDown(hold), .keyUp(hold)])
        do {
            _ = try await running.value
            XCTFail("Did not throw")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
        assertAllOff(kit)
    }

    func testANewTaskWaitsUntilTheOldOneIsOver() async throws {
        let kit = kit
        let brain = StreamingBrain(log: kit.log) { turn, write in
            write(turn.request == "Old" ? "@do key a\n" : "@do wait 0\n@do done \"New.\"\n")
        }
        let loop = kit.loop(brain, hands: holdingHands(kit))
        let old = Task { try await loop.run("Old", pictures: LoopKit.onePicture) }
        await waitUntil("the key going down") { !kit.poster.events.isEmpty }
        let new = try await loop.run("New", pictures: LoopKit.onePicture)
        let first = try await old.value
        XCTAssertEqual(first, .stopped(.app))
        XCTAssertEqual(new, .done("New."))
        let marks = kit.log.all.filter { $0.hasSuffix("settling") || $0 == "begin listing" }
        XCTAssertEqual(marks, [
            "begin listing", "begin settling", "end settling", "begin listing", "begin settling", "end settling",
        ])
    }

    func testStoppingWithoutATaskDoesNothing() async throws {
        let loop = kit.loop(ScriptedBrain(["Hello."]))
        loop.stop(.app)
        let outcome = try await loop.run()
        XCTAssertEqual(outcome, .answered)
    }

    // MARK: - Errors

    func testALostConnectionIsThrownAndTheStepsInLineDoNotRun() async throws {
        let kit = kit
        let brain = StreamingBrain(log: kit.log) { _, write in
            write("@do key a\n@do key b\n@do key c")
            throw Offline()
        }
        let hands = ScriptedHands(log: kit.log) { _, _, _ in try await Task.sleep(for: .milliseconds(30)) }
        await assertThrows(Offline()) { try await kit.loop(brain, hands: hands).run() }
        XCTAssertLessThanOrEqual(kit.performed.count, 1)
        XCTAssertNil(kit.watcher.onStop)
    }

    func testNothingIsDoneWhenTheUserCouldNotStopIt() async throws {
        kit.watcher.isAllowed = false
        do {
            _ = try await kit.loop(ScriptedBrain(["@do key a\n"])).run()
            XCTFail("Did not throw")
        } catch {
            XCTAssertTrue(error is FakeWatcher.NotAllowed, "\(error)")
        }
        XCTAssertEqual(kit.performed, [])
        XCTAssertEqual(kit.stage.approached, [])
    }

    // MARK: - Time

    func testTheClockStandsStillWhilePaused() async throws {
        let stop = TaskStop(gate: InputGate(poster: kit.poster))
        let clock = TaskClock(limit: .milliseconds(60), stop: stop)
        clock.start()
        clock.pause()
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertFalse(clock.isOver)
        clock.start()
        await waitUntil("the end") { clock.isOver }
        XCTAssertEqual(stop.gate.stopReason, .app)
    }

    func testAPauseThatComesJustInTimeCounts() async throws {
        let stop = TaskStop(gate: InputGate(poster: kit.poster))
        let clock = TaskClock(limit: .milliseconds(5), stop: stop)
        clock.start()
        await Task.yield()
        // The time runs out while the main thread is busy, so the clock hears of it only after the pause.
        usleep(50_000)
        clock.pause()
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertFalse(clock.isOver)
        XCTAssertNil(stop.gate.stopReason)
    }

    func testAStopThatCameFirstIsTheReason() async throws {
        let stop = TaskStop(gate: InputGate(poster: kit.poster))
        let clock = TaskClock(limit: .milliseconds(5), stop: stop)
        stop.halt(.mouse)
        clock.start()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(clock.isOver)
        XCTAssertEqual(stop.gate.stopReason, .mouse)
    }

    func testWorkThatTakesTooLongIsLeftBehind() async {
        let start = ContinuousClock.now
        // Ignores being cancelled for a while, as a stage might.
        let late: Bool? = await outcome(within: .milliseconds(20)) {
            await withCheckedContinuation { done in
                DispatchQueue.global().asyncAfter(deadline: .now() + 1) { done.resume(returning: true) }
            }
        }
        XCTAssertNil(late)
        XCTAssertLessThan(start.duration(to: .now), .milliseconds(800))
        let inTime = await outcome(within: .seconds(5)) { "yes" }
        XCTAssertEqual(inTime, "yes")
    }
}
