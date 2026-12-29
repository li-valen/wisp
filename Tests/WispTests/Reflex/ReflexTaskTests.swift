import CoreGraphics
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// A program of Claude's in the whole app: who may start one, what the person sees meanwhile, and how it is stopped.
@MainActor
final class ReflexTaskTests: TogetherTestCase {
    /// Plays until it is let go, and then says what it did.
    private final class Runner: ReflexRunning, @unchecked Sendable {
        private let lock = NSLock()
        private var got: [ReflexOrder] = [], isLet = false
        var orders: [ReflexOrder] { lock.withLock { got } }
        func letGo() { lock.withLock { isLet = true } }
        func getReady(for look: ScreenLook) {}
        func run(_ order: ReflexOrder, at place: ReflexPlace, _ way: ReflexWay) async -> ReflexReport {
            lock.withLock { got.append(order) }
            while !lock.withLock({ isLet }), way.gate.stopReason == nil, !way.rest.breaksOff { await Task.yield() }
            return ReflexReport(end: way.rest.breaksOff ? .theySpoke : way.gate.stopReason == nil ? .quiet : .stopped, clicks: 12, seconds: 1)
        }
    }

    /// The hands of the other tests, with this in them.
    private final class PlayingHands: NotedHands, @unchecked Sendable {
        let runner = Runner()
        @MainActor override var tools: HandsTools { super.tools.with(reflexes: runner) }
    }

    private func script(_ replies: String...) {
        StubAPI.reset()
        StubAPI.script(replies.map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
    }

    private static let line = "Off we go.\n@do reflex 60 \"Playing the number game\" order()\n"

    func testASlipSaysWhatGoesOnAndGoesWithIt() async throws {
        let hands = PlayingHands(), app = try await wisp(hands)
        script(Self.line, "You got to 40.")
        app.ask("Play this game for me")
        try await eventually("it plays") { app.drawings.workSlips[.task] != nil }
        XCTAssertEqual(app.drawings.workSlips.shown?.words, "Playing the number game")
        XCTAssertEqual(app.drawings.workSlips.shown?.buttons.map(\.name), ["Stop"])
        hands.runner.letGo()
        try await finish(app)
        XCTAssertNil(app.drawings.workSlips[.task])
        XCTAssertEqual(hands.runner.orders.map(\.script), ["order()"])
        XCTAssertTrue(StubAPI.questions.count == 2)
        await app.shutdown()
    }

    func testStopOnTheSlipEndsIt() async throws {
        let hands = PlayingHands(), app = try await wisp(hands)
        script(Self.line, "never asked")
        app.ask("Play this game for me")
        try await eventually("it plays") { app.drawings.workSlips[.task] != nil }
        app.drawings.workSlips.shown?.buttons.first?.press()
        try await eventually("it is over") { app.drawings.workSlips[.task] == nil && !app.isActing }
        XCTAssertEqual(StubAPI.questions.count, 1, "Claude is not asked again")
        await app.shutdown()
    }

    /// The slip is the one of the task, so it stays with the next step.
    func testWhatIsSaidMeanwhileEndsItAndTheTaskGoesOn() async throws {
        let hands = PlayingHands(), app = try await wisp(hands)
        script(Self.line, "Only the red ones.\n@do key a\n@do done \"There.\"")
        app.ask("Play this game for me")
        try await eventually("it plays") { app.drawings.workSlips[.task]?.words == "Playing the number game" }
        app.ask("only the red ones")
        try await eventually("Claude has it") { StubAPI.questions.count == 2 }
        let sent = try sent(1).prompt
        XCTAssertTrue(sent.contains("They have just said: \"only the red ones\""))
        XCTAssertTrue(sent.contains("It ended because they said something."))
        // A line stands there for half a second at least.
        try await eventually("the slip says something else") { app.drawings.workSlips[.task]?.words != "Playing the number game" }
        try await finish(app)
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertNil(app.stoppedLog)
        await app.shutdown()
    }

    /// Everything is somewhere else after it, so a ring would be around nothing.
    func testAReflexEndsAGuide() async throws {
        let app = try await wisp()
        app.guide.course = GuideCourse(goal: "Play", steps: [GuideStep(number: 1, words: "Click Start.")])
        app.guide.isHandedOver = true
        app.isActing = true
        XCTAssertNotNil(app.guide.course, "One step is done for them")
        app.reflexBegins("Playing", at: nil)
        XCTAssertNil(app.guide.course)
        app.isActing = false
        await app.shutdown()
    }

    func testWithoutSuchWordsNoneBegins() async throws {
        let hands = PlayingHands(), app = try await wisp(hands)
        hands.runner.letGo()
        script(Self.line, "I can't do that here.")
        app.ask("What is this page about?")
        try await finish(app)
        XCTAssertEqual(hands.runner.orders, [])
        await app.shutdown()
    }

    func testTheNextQuestionHearsThatItWasStopped() {
        let log = TaskLog()
        log.reflexBegan("Playing the number game")
        log.reflexEnded(ReflexReport(end: .stopped, clicks: 12, keys: 0))
        log.end(.stopped(.escape))
        XCTAssertTrue(log.note?.contains("go on by itself, \"Playing the number game\", 12 clicks and 0 keys: done") ?? false, log.note ?? "")
        XCTAssertEqual(log.wordsForStop, "Stopped. Part of it is done.")
    }

    /// The panel closes a moment after a question was typed into it, and lets clicks through until then. What it covered at the beginning is part of the game.
    func testOnlyTheSlipIsNeverClicked() async throws {
        let app = try await wisp(PlayingHands()), slip = CGRect(x: 740, y: 1100, width: 320, height: 40)
        app.drawings.panelFrame = { CGRect(x: 600, y: 500, width: 320, height: 500) }
        app.drawings.ownWindows = [.shelf: CGRect(x: 0, y: 0, width: 300, height: 300), .work: slip]
        XCTAssertEqual(app.drawings.framesThatStop, [slip])
        app.drawings.ownWindows = [:]
        XCTAssertEqual(app.drawings.framesThatStop, [])
        await app.shutdown()
    }
}
