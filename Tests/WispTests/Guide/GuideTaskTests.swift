import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// "Do this one for me" is a task in the middle of a guide. Whatever is said meanwhile goes into the task, and the guide goes on after it.
@MainActor
final class GuideTaskTests: GuideTestCase {
    /// Wisp does the third step, and takes its time.
    private func doing(then more: String...) async throws -> AppState {
        cutter.slows = { if case .type = $0 { .milliseconds(120) } else { .zero } }
        let app = try await atGIF(["@do click e6\n" + (1 ... 20).map { "@do type \"\($0)\"\n" }.joined() + "@do done \"Done.\""] + more)
        app.ask("do this one for me")
        try await eventually("it is at work", within: 8) { app.isActing && self.cutter.performed.count >= 2 }
        return app
    }

    func testACorrectionGoesIntoTheTaskAndTheGuideGoesOn() async throws {
        let app = try await doing(then: "@do key return\n@do done \"The small one.\"", Self.drag)
        cutter.onDone = { [cutter] in cutter.scene.withLock { $0.place = .exporting } }
        app.ask("no, the smaller one")
        try await eventually("Claude has it", within: 8) { StubAPI.questions.count == 3 }
        XCTAssertTrue(try sent(2).prompt.contains("They have just said: \"no, the smaller one\""))
        XCTAssertNotNil(app.guide.course)
        try await shows("End", app)
        XCTAssertEqual(app.guide.course?.step?.number, 4)
        XCTAssertNil(app.stoppedLog)
        await app.shutdown()
    }

    func testItSaysHowManyStepsAreLeftAndWorksOn() async throws {
        let app = try await doing()
        app.ask("how many more?")
        try await eventually("it says so") { app.notice?.contains("3") == true || self.heard.all.last?.contains("3") == true }
        XCTAssertTrue(app.isActing)
        XCTAssertTrue(app.guide.isHandedOver)
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    func testStopTheGuideEndsBoth() async throws {
        for words in ["stop the guide", "I got it from here"] {
            let app = try await doing()
            app.ask(words)
            try await eventually(words) { !app.isActing && app.guide.course == nil && app.phase == .idle }
            XCTAssertNil(app.drawings.workSlips[.guide])
            XCTAssertNil(app.drawings.guideMark)
            XCTAssertEqual(StubAPI.questions.count, 2, words)
            await app.shutdown()
            StubAPI.reset()
        }
    }

    /// The same as Escape twice, and the Stop on the slip.
    func testStopAloneOnlyStopsTheStep() async throws {
        let app = try await doing()
        app.ask("stop")
        try await eventually("it has stopped") { !app.isActing }
        try await eventually("the guide is there again", within: 8) { app.drawings.workSlips.shown?.buttons.count == 3 && app.phase == .idle }
        XCTAssertNotNil(app.guide.course)
        XCTAssertEqual(app.guide.isHandedOver, false)
        await app.shutdown()
    }

    /// The task is stopped, and the step is theirs again.
    func testEscapeTwiceStopsTheStepAndNotTheGuide() async throws {
        let app = try await doing()
        app.stoppedByThem()
        XCTAssertFalse(app.isActing)
        XCTAssertNotNil(app.guide.course)
        try await eventually("the guide is there again", within: 8) { app.drawings.workSlips.shown?.buttons.map(\.name) == ["Back", "Next", "End the guide"] }
        await app.shutdown()
    }

    /// Its Next is what they need then, and the next ring says that it has worked.
    func testTheEndOfTheTaskDoesNotHideTheSlipOfTheGuide() async throws {
        let app = try await doing()
        app.taskSlip.timing.patience = .zero
        try await eventually("the task has the slip", within: 8) { app.drawings.workSlips.shown?.buttons.map(\.name) == ["Stop"] }
        try await eventually("the task is over", within: 15) { !app.isActing }
        XCTAssertEqual(app.drawings.workSlips.shown?.buttons.map(\.name), ["Back", "Next", "End the guide"])
        await app.shutdown()
    }

    /// A question in between is answered in a sentence. Two things that lead the person at once would be in each other's way.
    func testNoGuideBeginsWhileATaskGoesOn() async throws {
        let app = try wisp("@do click e1\n" + (1 ... 20).map { "@do type \"\($0)\"\n" }.joined() + "@do done \"Done.\"", Self.first + "\n@do done \"Done.\"")
        cutter.slows = { if case .type = $0 { .milliseconds(120) } else { .zero } }
        app.ask("Write it down")
        try await eventually("it is at work", within: 8) { app.isActing && self.cutter.performed.count >= 2 }
        app.ask(Self.howTo)
        try await eventually("Claude has it", within: 8) { StubAPI.questions.count == 2 }
        XCTAssertFalse(try sent(1).prompt.contains("@guide"))
        try await eventually("it is over", within: 8) { app.phase == .idle }
        XCTAssertNil(app.guide.course)
        XCTAssertNil(app.drawings.workSlips[.guide])
        await app.shutdown()
    }
}
