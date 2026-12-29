import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// How a task ends for whoever has asked for it: what is still shown and said, and what they hear about it.
@MainActor
final class TaskOutcomeTests: TogetherTestCase {
    private static let export = "@circle 600 500 80 40 \"Export\"\n"

    /// What Claude writes in this round, and nothing of the round before.
    private func script(_ replies: String...) {
        StubAPI.reset()
        StubAPI.script(replies.map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
    }

    /// All labels that could be seen, in their order, until the answer is over.
    private func seen(_ app: AppState) async throws -> [String] {
        var seen: [String] = []
        try await eventually("it is over", within: 20) {
            if let label = self.marks(app).last, seen.last != label { seen += [label] }
            return app.phase == .idle
        }
        return seen
    }

    private final class NotedStage: CompanionStage {
        let frame: CGRect, model: CompanionModel
        init(_ frame: CGRect, _ model: CompanionModel) { (self.frame, self.model) = (frame, model) }
        func show() {}
        func close() {}
        func place(at center: CGPoint, opacity: Double) {}
    }

    /// What is seen around the ember and beside it.
    private func overlay(_ app: AppState) throws -> CompanionModel {
        var stage: NotedStage?
        let overlay = Overlay(state: app, screens: { [CGRect(x: 0, y: 0, width: 1512, height: 945)] }) { frame, model in
            let made = NotedStage(frame, model)
            stage = made
            return made
        }
        app.overlay = overlay
        overlay.show()
        return try XCTUnwrap(stage).model
    }

    // MARK: - While it goes on

    /// The strokes of the voice went on around the ember for all steps, and while Wisp waited for a yes.
    func testTheEmberOnlyLooksAsIfItTalksWhileItTalks() async throws {
        voice = patient(0.3)
        saysYes = true
        let hands = NotedHands()
        hands.slows = { if case .type = $0 { .seconds(1) } else { .zero } }
        let app = try await wisp(hands), model = try overlay(app)
        var asked: [Bool] = []
        onAsked = { asked += [model.phase == .thinking, model.isAsking] }
        script("Sure, one moment.\n@do type \"Milk\"\n@do click e1\n@do done \"It is sent.\"")
        app.ask("Send it")
        try await eventually("it talks") { model.phase == .speaking }
        try await eventually("it works") { app.isActing && !app.speaker.isSpeaking }
        XCTAssertEqual([app.phase, model.phase], [.thinking, .thinking])
        try await finish(app)
        XCTAssertEqual(asked, [true, true], "Nothing goes on while the question is open")
        XCTAssertFalse(model.isAsking)
        XCTAssertEqual(heard.all.last, "It is sent.")
        await app.shutdown()
    }

    // MARK: - Without the permission

    private final class RefusingWatcher: StopWatching {
        func start(_ onStop: @escaping @MainActor (StopReason) -> Void) throws { throw AccessError.notAllowed }
        func stop() {}
    }

    private final class RefusedHands: NotedHands, @unchecked Sendable {
        private lazy var refusing = MainActor.assumeIsolated { RefusingWatcher() }
        @MainActor override var tools: HandsTools {
            HandsTools(listing: self, hands: self, settling: self, watcher: refusing, poster: self, person: .away)
        }
    }

    /// macOS has taken it back. Pointing needs none, and the answer broke off in its first sentence.
    func testWhatWasSaidUntilThenIsHeardAndSeenFirst() async throws {
        voice = patient(0.4)
        let hands = RefusedHands(), app = try await wisp(hands)
        script(Self.ring + Self.export + "And that is the other one.\n@do type \"Milk\"\n@do done \"It is on your list.\"")
        app.ask("Where are both buttons? And put milk on my list")
        var labels: [String] = []
        try await eventually("it has failed", within: 15) {
            if let label = self.marks(app).last, labels.last != label { labels += [label] }
            return if case .failed = app.phase { true } else { false }
        }
        XCTAssertEqual(labels, ["Share", "Export"])
        XCTAssertEqual(heard.all, ["It is up here.", "And that is the other one."])
        XCTAssertEqual(hands.performed, [])
        XCTAssertTrue(app.permissions.isWantedForSteps)
        app.dismissFailure()
        await app.shutdown()
    }

    // MARK: - The connection is lost

    /// "The connection closed" sounds as if nothing had happened, and the question is back in the field.
    func testWhatWasDoneBeforeAConnectionWasLostIsSaid() async throws {
        for (step, words) in [("@do click e1\n", "It was already sent."), ("@do key cmd+n\n", "Part of it is done.")] {
            saysYes = true
            let hands = NotedHands(commandTime: .milliseconds(300)), app = try await wisp(hands)
            script("Sure.\n" + step)
            app.ask("Send it")
            try await eventually("it was done") { hands.performed.count == 1 }
            (StubAPI.stop, StubAPI.answer) = (nil, [])  // the line is cut before the next reply has ended
            try await eventually("it has failed") { if case .failed = app.phase { true } else { false } }
            guard case let .failed(message) = app.phase else { return XCTFail("It has not failed") }
            XCTAssertTrue(message.hasSuffix(words), message)
            app.dismissFailure()
            await app.shutdown()
        }
    }

    // MARK: - Something else is asked

    /// "Stop, and ..." is no part of the task any more. They look at something else, and the task was behind that. So they have to see that it is over.
    func testAQuestionThatEndsATaskSaysSo() async throws {
        for (isDone, words) in [(false, "I stopped what I was doing."), (true, "I stopped what I was doing. Part of it is done.")] {
            voice = patient(0.3)
            let hands = NotedHands()
            hands.slows = { if case .type = $0 { .seconds(5) } else { .zero } }
            let app = try await wisp(hands), model = try overlay(app)
            var shown: [String] = []
            let watching = model.$bubble.compactMap { $0?.text }.sink { shown += [$0] }
            script("Sure.\n" + (isDone ? "@do key cmd+n\n" : "") + "@do type \"Milk\"\n", "The sea rises and falls.")
            app.ask("Put milk on my list")
            try await eventually("it types") { hands.performed.contains { $0.contains("Milk") } }
            app.ask("Stop, and tell me what a tide is")
            try await eventually("they see it") { shown.contains(words) }
            try await finish(app)
            XCTAssertFalse(heard.all.contains { $0.contains("stopped") }, "Nobody has to listen to it")
            XCTAssertEqual(heard.all.last, "The sea rises and falls.")
            watching.cancel()
            await app.shutdown()
        }
    }

    /// It stands beside the pointer, and so does what the answer shows.
    func testItMakesWayForWhatTheAnswerShows() async throws {
        voice = patient(0.3)
        let hands = NotedHands()
        hands.slows = { if case .type = $0 { .seconds(5) } else { .zero } }
        let app = try await wisp(hands), model = try overlay(app)
        var shown: [String] = []
        let watching = model.$bubble.compactMap { $0?.text }.sink { shown += [$0] }
        script("Sure.\n@do type \"Milk\"\n", "The moon pulls it up.\n@board flow \"Tide\"\n@node a \"Moon\" start\n@node b \"High water\"\n@edge a b\nTwice a day.")
        app.ask("Put milk on my list")
        try await eventually("it types") { !hands.performed.isEmpty }
        app.ask("Stop, and tell me what a tide is")
        try await eventually("the board is there") { !app.drawings.boards.isEmpty }
        XCTAssertTrue(shown.contains("I stopped what I was doing."), "They have seen it before")
        XCTAssertNil(app.notice)
        XCTAssertNil(model.bubble)
        try await finish(app)
        watching.cancel()
        await app.shutdown()
    }

    // MARK: - At the end

    /// What a task finds out goes on a board, and captions make way for that. The last sentence stood there while the voice was still at the first. The panel has
    /// it at once, for whoever opens it.
    func testTheLastSentenceIsNotShownBeforeItIsSaid() async throws {
        voice = patient(0.5)
        let app = try await wisp(), model = try overlay(app), last = "Tomorrow it opens again at ten."
        var shownEarly: [String] = []
        let watching = model.$bubble.map { $0?.text }.merge(with: model.$written.map { $0?.slip.text.words }).sink { [heard] text in
            if let text, text.contains(last), heard.all.last != last { shownEarly += [heard.all.last ?? ""] }
        }
        script("One moment.\n@do key cmd+n\n", "The library closes at nine tonight.\n@board flow \"Library\"\n@node a \"Open\" start\n@node b \"Closed\"\n@edge a b\nIt is on the board.\n" + last)
        app.ask("Look up when the library closes")
        try await eventually("the task is over") { app.notice == last }
        XCTAssertNotEqual(heard.all.last, last)
        try await finish(app)
        XCTAssertEqual(heard.all.last, last)
        XCTAssertEqual(shownEarly, [])
        XCTAssertEqual(app.notice, last)
        watching.cancel()
        await app.shutdown()
    }

    // MARK: - All of it was said

    /// Claude marks two places, says what is there and has nothing to add. That is no line that makes no sense: another look would take the marks away.
    func testDoneWithoutASentenceEndsTheTaskAndLeavesTheMarks() async throws {
        for done in ["@do done \"\"", "@do done"] {
            voice = patient(0.4)
            let app = try await wisp()
            script("One moment.\n@do key cmd+n\n", Self.ring + Self.export + "And that is the other one.\n" + done)
            app.ask("Make a new one, and tell me where both buttons are")
            let labels = try await seen(app)
            XCTAssertEqual(StubAPI.questions.count, 2, done)
            XCTAssertEqual(labels, ["Share", "Export"], done)
            XCTAssertEqual(app.notice, "And that is the other one.", done)
            await app.shutdown()
        }
    }
}
