import CoreGraphics
import Dispatch
import XCTest
@testable import WispHandsCore

/// Who waits for whom: a question for the list of controls, a task for the mouse, and Claude for the screen.
@MainActor
final class HandsPatienceTests: XCTestCase {
    private let kit = LoopKit()

    // MARK: - The list

    /// Reads the window with calls that block, on a queue of its own, as the real reader does. Whatever else it is asked stands in line.
    private actor BusyReader: ElementListing {
        private let queue = DispatchSerialQueue(label: "wisp.test.reader")
        nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }
        private let time: UInt32
        private var reads = 0
        private(set) var calls: [String] = []

        /// - Parameter slowRead: Which reading takes long, counted from 1.
        private let slowRead: Int
        init(_ time: Duration, slowRead: Int = 1) { (self.time, self.slowRead) = (UInt32(time / .microseconds(1)), slowRead) }

        func begin() { calls.append("begin") }
        func adopt(_ list: ElementList) { calls.append("adopt") }
        func read() -> ElementList {
            reads += 1
            if reads == slowRead { usleep(time) }
            return ElementList(app: FrontApp(name: "Mail", bundleID: "com.apple.mail"), elements: [])
        }
        func preview(isNew: Bool) -> ElementList { read() }
        func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim {
            calls.append("aim")
            return Aim(context: ActionContext(app: FrontApp(name: "Mail", bundleID: "com.apple.mail")))
        }
    }

    func testAQuestionDoesNotWaitForAReaderThatIsBusy() async throws {
        let reader = BusyReader(.seconds(2))
        let brain = StreamingBrain(log: kit.log) { _, write in write("The blue one.") }
        let loop = kit.loop(brain, listing: reader)
        loop.lookAhead()
        try await Task.sleep(for: .milliseconds(50))
        let start = ContinuousClock.now
        let running = Task { try await loop.run() }
        await waitUntil("the question") { !brain.turns.isEmpty }
        XCTAssertLessThan(start.duration(to: .now), .seconds(1), "the list takes two")
        let outcome = try await running.value
        XCTAssertEqual(outcome, .answered)
        XCTAssertLessThan(start.duration(to: .now), .seconds(1), "and neither does its end")
    }

    /// The answer to an early question is there already, while the list from the release is still being read.
    func testAnEarlyAnswerDoesNotWaitForTheSecondList() async throws {
        let reader = BusyReader(.seconds(2), slowRead: 2)
        let brain = StreamingBrain(log: kit.log) { _, write in write("The blue one.") }
        let loop = kit.loop(brain, listing: reader)
        let early = loop.peek()
        await early.isRead(within: .seconds(5))
        loop.lookAhead()
        loop.use(early)
        try await Task.sleep(for: .milliseconds(50))
        let start = ContinuousClock.now
        _ = try await loop.run()
        XCTAssertLessThan(start.duration(to: .now), .seconds(1))
    }

    /// The first step does wait, or numbers would still mean what they did in the task before.
    func testTheFirstStepWaitsUntilNumbersMeanSomething() async throws {
        let reader = BusyReader(.milliseconds(400))
        let loop = kit.loop(ScriptedBrain(["@do click e1\n@do done \"Yes.\"\n"]), listing: reader)
        loop.lookAhead()
        try await Task.sleep(for: .milliseconds(50))
        let outcome = try await loop.run()
        XCTAssertEqual(outcome, .done("Yes."))
        let calls = await reader.calls
        XCTAssertEqual(calls, ["begin", "aim", "aim"])
    }

    // MARK: - The mouse

    /// The screen has turned dark, and the hand goes to the mouse while Claude writes that it is done.
    func testTheMouseBetweenTwoTurnsDoesNotStopATaskThatIsDone() async throws {
        let (kit, watcher) = (kit, CountingWatcher(log: kit.log))
        let brain = StreamingBrain(log: kit.log) { turn, write in
            guard turn.number > 1 else { return write("@do click e1\n") }
            await watcher.onStop?(.mouse)
            write("It is dark now.")
        }
        let listing = ScriptedListing { _, _ in Aim(point: .zero) }
        let outcome = try await kit.loop(brain, listing: listing, watcher: watcher).run()
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(kit.stage.heard, "|It is dark now.|")
    }

    func testTheMouseWhileTheLastStepSettlesDoesNotTakeItBack() async throws {
        let watcher = CountingWatcher(log: kit.log)
        let settling = MovingSettler { command in if case .click = command { await watcher.onStop?(.mouse) } }
        let loop = HandsLoop(
            brain: ScriptedBrain(["@do click e1 sends\n@do done \"Sent.\"\n"]), pictures: FakePictures(log: kit.log),
            listing: ScriptedListing { _, _ in Aim(point: .zero) }, hands: FakeHands(log: kit.log), settling: settling, watcher: watcher,
            stage: kit.stage, poster: kit.poster, settings: HandsSettings(), mark: .plain
        )
        let outcome = try await loop.run()
        XCTAssertEqual(outcome, .done("Sent."))
    }

    func testTheMouseStillStopsWhatIsLeftToDo() async throws {
        let (kit, watcher) = (kit, CountingWatcher(log: kit.log))
        let brain = StreamingBrain(log: kit.log) { _, write in
            write("@do click e1\n")
            await waitUntil("the first step") { kit.performed.count == 1 }
            try await Task.sleep(for: .milliseconds(20))
            await watcher.onStop?(.mouse)
            write("@do click e2\n")
        }
        let outcome = try await kit.loop(brain, listing: ScriptedListing { _, _ in Aim(point: .zero) }, watcher: watcher).run()
        XCTAssertEqual(outcome, .stopped(.mouse))
        XCTAssertEqual(kit.performed.count, 1)
    }

    /// In the middle of a step nothing has changed: it ends at once.
    func testTheMouseStopsAStepAtOnce() async throws {
        let (kit, watcher) = (kit, CountingWatcher(log: kit.log))
        let hands = ScriptedHands(log: kit.log) { _, _, _ in try await Task.sleep(for: .seconds(30)) }
        let running = Task { try await kit.loop(ScriptedBrain(["@do key a\n"]), hands: hands, watcher: watcher).run() }
        await waitUntil("the step") { kit.performed.count == 1 }
        watcher.onStop?(.mouse)
        let outcome = try await running.value
        XCTAssertEqual(outcome, .stopped(.mouse))
    }

    /// Whoever clicks "Go ahead" moves the hand away after that. The step that was just allowed waits for it.
    func testAfterAYesTheStepWaitsForTheHand() async throws {
        let watcher = CountingWatcher(log: kit.log)
        let end = ContinuousClock.now + .milliseconds(900)
        watcher.stillness = { end > .now ? .zero : .milliseconds(250) }
        let outcome = try await kit.loop(ScriptedBrain(["@do click 5 5 sends\n@do done \"Sent.\""]), watcher: watcher).run()
        XCTAssertEqual(outcome, .done("Sent."))
        XCTAssertGreaterThanOrEqual(ContinuousClock.now, end, "nobody listens to the mouse before the hand is at rest")
        XCTAssertEqual(watcher.starts, 2)
    }

    // MARK: - Claude

    /// The instructions say so. A reply that only waits in words is the end.
    func testAReplyWithoutAStepEndsTheTaskAndAWaitDoesNot() async throws {
        let words = ScriptedBrain(["@do open \"Safari\"\n", "The page is still loading.", "Never asked for."])
        let ended = try await kit.loop(words).run()
        XCTAssertEqual(ended, .answered)
        var turns = await words.turns
        XCTAssertEqual(turns.count, 2)
        let waits = ScriptedBrain(["@do open \"Safari\"\n", "@do wait\n", "@do done \"It is here.\"\n"])
        let done = try await LoopKit().loop(waits).run()
        XCTAssertEqual(done, .done("It is here."))
        turns = await waits.turns
        XCTAssertEqual(turns.count, 3)
    }
}

/// Tells somebody when it waits for the screen after a command.
private struct MovingSettler: ScreenSettling {
    let onSettle: @Sendable (HandCommand) async -> Void

    func begin() {}
    func settle(_ moment: SettleMoment) async { if case let .after(command) = moment { await onSettle(command) } }
    func end() {}
}
