import WispHandsCore
import XCTest
@testable import Wisp

/// The slip of a task from its first step to its end, with made-up hands and a made-up Claude. No window is opened here.
@MainActor
final class TaskSlipTests: HandsTestCase {
    private func words(_ app: AppState) -> String? { app.drawings.workSlips.shown?.words }

    /// It types until somebody stops it. The slip comes after a moment.
    private func working(_ hands: NotedHands = NotedHands(), patience: Duration = .milliseconds(30)) async throws -> AppState {
        hands.slows = { if case .type = $0 { .seconds(30) } else { .zero } }
        let app = try app(hands)
        (app.taskSlip.timing.patience, app.taskSlip.timing.pace) = (patience, .zero)
        answer("Sure.\n@do open \"Notes\"\n@do type \"Milk and eggs\"\n@do done \"It is there.\"")
        app.ask("Write a list with milk and eggs")
        try await eventually("it types") { hands.performed.count == 2 }
        return app
    }

    private func press(_ app: AppState, _ name: String = "Stop") throws {
        try XCTUnwrap(app.drawings.workSlips.shown?.buttons.first { $0.name == name }).press()
    }

    // MARK: - While it goes on

    func testItSaysWhatIsDoneWithAStopAndNeverWhatIsTyped() async throws {
        let app = try await working()
        try await eventually("the slip is there") { self.words(app) == "Typing into Mail" }
        let slip = try XCTUnwrap(app.drawings.workSlips.shown)
        XCTAssertEqual(slip.buttons.map(\.name), ["Stop"])
        XCTAssertEqual(slip.steps, [.init(words: "Opening Notes", state: .done), .init(words: "Typing into Mail", state: .underWay)])
        XCTAssertFalse("\(slip)".contains("Milk"))
        await app.shutdown()
        XCTAssertNil(words(app))
    }

    func testAShortTaskShowsNoSlipAtAll() async throws {
        let app = try app(NotedHands())
        var shown: [String] = []
        let watch = app.drawings.workSlips.$shown.sink { shown += [$0?.words].compactMap { $0 } }
        defer { watch.cancel() }
        answer("@do key cmd+n\n@do done \"It is there.\"")
        try await ask(app, "Make a new message")
        XCTAssertEqual(shown, [])
        await app.shutdown()
    }

    func testItComesAfterASecond() {
        let timing = TaskSlip.Timing()
        XCTAssertEqual([timing.patience, timing.ending], [.seconds(1), .seconds(4)])
    }

    func testAnAnswerWithoutStepsHasNone() async throws {
        let app = try app(NotedHands())
        app.taskSlip.timing.patience = .zero
        answer("The blue one.")
        try await ask(app, "Which one is new?")
        XCTAssertNil(words(app))
        await app.shutdown()
    }

    /// The question lies in a window of its own, and somebody may only see the slip.
    func testItSaysThatItWaitsForAYes() async throws {
        let app = try app(NotedHands(), asking: { @MainActor in
            do { try await Task.sleep(for: .seconds(30)) } catch { return false }
            return true
        })
        app.taskSlip.timing.patience = .milliseconds(10)
        answer(Self.answerToSend)
        app.ask("Send this to Anna")
        try await eventually("it asks") { self.words(app) == "Waiting for you" }
        try press(app)
        XCTAssertFalse(app.isActing, "Stop also ends the question")
        XCTAssertNil(words(app))
        await app.shutdown()
    }

    func testItSaysThatItWaitsUntilTheyPause() async throws {
        let app = try await working()
        try await eventually("the slip is there") { self.words(app) != nil }
        app.waits(for: .window)
        XCTAssertEqual(words(app), "Waiting for you")
        app.waits(for: nil)
        XCTAssertEqual(words(app), "Typing into Mail")
        await app.shutdown()
    }

    func testThePanelSaysTheSame() async throws {
        let app = try await working(patience: .milliseconds(400))
        app.notice = nil
        XCTAssertEqual(app.wordsAtWork, "Working. Press Esc twice to stop.")
        try await eventually("the slip is there") { self.words(app) != nil }
        XCTAssertEqual(app.wordsAtWork, "Typing into Mail.")
        await app.shutdown()
    }

    func testShortStepsDoNotFlicker() async throws {
        let app = try await working()
        try await eventually("the slip is there") { self.words(app) == "Typing into Mail" }
        app.taskSlip.timing.pace = .milliseconds(150)
        app.taskSlip.approaches(.focus(app: "One"), Aim())
        app.taskSlip.approaches(.focus(app: "Two"), Aim())
        app.taskSlip.approaches(.focus(app: "Three"), Aim())
        XCTAssertNotEqual(words(app), "Going to Three")
        try await eventually("the newest line") { self.words(app) == "Going to Three" }
        await app.shutdown()
    }

    /// They read something else while Wisp works behind it: the slip has to keep off the tools of their window, and not of the one that the task is in.
    func testItKeepsOffTheToolsOfTheWindowThatIsInFrontBeforeItComes() async throws {
        let app = try await working(patience: .milliseconds(100)), slips = app.drawings.workSlips
        XCTAssertNil(slips.controls)
        try await eventually("they are known") { slips.controls != nil }
        XCTAssertNil(slips.shown, "before it hangs anywhere")
        XCTAssertEqual(slips.controls, [QuartzSpace.flipped(CGRect(x: 10, y: 10, width: 60, height: 8), mainHeight: TaskCamera.mainHeight)])
        try await eventually("the slip is there") { self.words(app) != nil }
        try press(app)
        XCTAssertNil(slips.controls, "the next one looks for itself")
        await app.shutdown()
    }

    func testItWaitsForNoWindowThatTakesLongToRead() async throws {
        let app = try await working()
        app.taskSlip.findControls = {
            do { try await Task.sleep(for: .seconds(30)) } catch { return nil }
            return []
        }
        app.isActing = false
        app.isActing = true
        try await eventually("the slip is there") { self.words(app) != nil }
        XCTAssertNil(app.drawings.workSlips.controls)
        await app.shutdown()
    }

    // MARK: - Stop

    func testStopEndsItAtOnceAndTheHandsWithIt() async throws {
        let app = try await working()
        try await eventually("the slip is there") { self.words(app) != nil }
        let began = ContinuousClock.now
        try press(app)
        XCTAssertLessThan(began.duration(to: .now), .milliseconds(100))
        XCTAssertFalse(app.isActing)
        XCTAssertEqual(app.phase, .idle)
        XCTAssertNil(words(app))
        XCTAssertEqual(app.notice, "Stopped. Part of it is done.")
        XCTAssertEqual(app.hands.log.trace.end, .stopped(.app))
        await app.shutdown()
    }

    /// Its hands rest then, and the words of the person are not known yet.
    func testStopWorksWhileTheyHoldTheKeysAndTheyAreHeardAllTheSame() async throws {
        let app = try await working()
        try await eventually("the slip is there") { self.words(app) != nil }
        app.beginListening()
        try press(app)
        XCTAssertFalse(app.isActing)
        XCTAssertEqual(app.phase, .listening)
        await app.shutdown()
    }

    /// The slip only lets a click through where one is meant for what lies under it.
    func testItIsToldWhereAStepUsesTheMouse() async throws {
        let app = try app(NotedHands()), slips = app.drawings.workSlips
        await app.lends(true, for: Aim(point: CGPoint(x: 40, y: 20), end: CGPoint(x: 90, y: 20)))
        XCTAssertEqual(slips.aims.map(\.x), [40, 90])
        await app.lends(false, for: Aim())
        XCTAssertEqual(slips.aims, [])
        await app.lends(true, for: Aim())
        XCTAssertEqual(slips.aims, [], "only keys")
        await app.lends(false, for: Aim())
        await app.shutdown()
    }

    func testAnOldStopEndsNothingNew() async throws {
        let app = try await working()
        try await eventually("the slip is there") { self.words(app) != nil }
        let old = try XCTUnwrap(app.drawings.workSlips.shown?.buttons.first)
        try press(app)
        app.phase = .speaking
        old.press()
        XCTAssertEqual(app.phase, .speaking)
        await app.shutdown()
    }

    // MARK: - The end

    private func ending(_ reply: String, stays: Duration = .seconds(30), isPointedAt: Bool = false) async throws -> AppState {
        let hands = NotedHands(commandTime: .milliseconds(200)), app = try app(hands)
        app.drawings.workSlips.isPointedAt = isPointedAt
        app.taskSlip.timing = .init(patience: .milliseconds(10), pace: .zero, ending: stays, look: .milliseconds(10))
        answer(reply)
        app.ask("Do it")
        try await eventually("it is over") { hands.performed.count > 0 && !app.isActing }
        return app
    }

    func testAtTheEndItSaysSoWithATickAndThenItGoes() async throws {
        let app = try await ending("@do key cmd+n\n@do done \"Milk is on your list.\"", stays: .seconds(1))
        XCTAssertEqual(words(app), "Done in Mail")
        XCTAssertEqual(app.drawings.workSlips.shown?.isDone, true)
        XCTAssertEqual(app.drawings.workSlips.shown?.buttons, [])
        try await eventually("it goes") { self.words(app) == nil }
        await app.shutdown()
    }

    func testItStaysWhileSomebodyReadsTheSteps() async throws {
        let app = try await ending("@do key cmd+n\n@do done \"It is there.\"", stays: .milliseconds(20), isPointedAt: true)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertNotNil(words(app))
        app.drawings.workSlips.isPointedAt = false
        try await eventually("it goes") { self.words(app) == nil }
        await app.shutdown()
    }

    func testAClickOnTheLastWordsTakesThemAway() async throws {
        let app = try await ending("@do key cmd+n\n@do done \"It is there.\"")
        app.drawings.workSlips.shown?.onClick?()
        XCTAssertNil(words(app))
        await app.shutdown()
    }

    func testItGoesAtOnceWhenClaudeAnswersOrAsks() async throws {
        let hands = NotedHands(commandTime: .milliseconds(200)), app = try app(hands)
        app.taskSlip.timing = .init(patience: .milliseconds(10), pace: .zero, ending: .seconds(30))
        answer("@do key cmd+n\n", "Which list?")
        app.ask("Do it")
        try await eventually("it is over") { hands.performed.count > 0 && !app.isActing }
        XCTAssertNil(words(app))
        await app.shutdown()
    }

    func testANewTaskBeginsWithoutTheEndOfTheLastOne() async throws {
        let app = try await ending("@do key cmd+n\n@do done \"It is there.\"")
        app.taskSlip.timing.patience = .seconds(30)
        app.isActing = true
        XCTAssertNil(words(app))
        app.isActing = false
        XCTAssertNil(words(app), "it was too short for a slip")
        await app.shutdown()
    }

    func testItIsGoneAfterEveryOtherWayInWhichATaskEnds() async throws {
        for (name, end) in [
            ("lock", { $0.macWasLocked() }), ("forget", { $0.clearHistory() }), ("failure", { $0.fail("No") }), ("panel", { $0.cancel() }),
            ("question", { $0.ask("Stop, and which one is new?") }), ("connection", { $0.use(.plan) }),
        ] as [(String, (AppState) -> Void)] {
            let app = try await working()
            try await eventually("the slip is there") { self.words(app) != nil }
            end(app)
            XCTAssertNil(app.drawings.workSlips.shown?.buttons.first, name)
            XCTAssertFalse(app.isActing, name)
            await app.shutdown()
            XCTAssertNil(words(app), name)
            StubAPI.reset()
        }
    }

    func testEscapeTwiceTakesItAway() async throws {
        let hands = NotedHands(), app = try await working(hands)
        try await eventually("the slip is there") { self.words(app) != nil }
        hands.watcher.onStop?(.escape)
        try await eventually("it stopped") { !app.isActing }
        XCTAssertNil(words(app))
        await app.shutdown()
    }
}
