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
            while !lock.withLock({ isLet }), way.gate.stopReason == nil { await Task.yield() }
            return ReflexReport(end: way.gate.stopReason == nil ? .quiet : .stopped, clicks: 12, seconds: 1)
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
        XCTAssertTrue(app.drawings.isReflexing)
        hands.runner.letGo()
        try await finish(app)
        XCTAssertNil(app.drawings.workSlips[.task])
        XCTAssertFalse(app.drawings.isReflexing)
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

    func testWithoutSuchWordsNoneBegins() async throws {
        let hands = PlayingHands(), app = try await wisp(hands)
        hands.runner.letGo()
        script(Self.line, "I can't do that here.")
        app.ask("What is this page about?")
        try await finish(app)
        XCTAssertEqual(hands.runner.orders, [])
        XCTAssertFalse(app.drawings.isReflexing)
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
}
