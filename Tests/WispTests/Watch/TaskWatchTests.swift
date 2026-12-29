import LiveWatchCore
import LiveWatchFakes
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// When Wisp watches the screens, for which macOS shows its "currently sharing" sign: from the first step of a task to its end, and never
/// for a question.
@MainActor
final class TaskWatchTests: WatchTestCase {
    private static let twoTurns = ["Sure.\n@do key cmd+n\n", "@do done \"It is there.\""]

    // MARK: - Questions

    func testAnAnswerWithoutStepsNeverStartsIt() async throws {
        let hands = NotedHands()
        let app = try app(hands)
        answer(
            "It is blue.", "Look here.\n@point 60 40 \"This one\"\n@box 10 10 80 40 \"Here\"\n", "It is done.\n@do done \"It is done.\"\n",
            "@board \"Plan\"\n@node a \"First\"\nThat is the plan."
        )
        for question in ["What color is it?", "Where is it?", "Is it done?", "Draw me a plan"] {
            app.ask(question)
            try await finish(app)
            XCTAssertFalse(app.lastReply.isEmpty)
        }
        // A step that must not run, because the answer is one to look at.
        answer("@do key cmd+n\nIt is x.")
        app.ask("Give me the LaTeX for this")
        try await finish(app)
        XCTAssertEqual(hands.performed, [])
        XCTAssertEqual(feed.timesWanted, 0)
        XCTAssertEqual(try whoTookThem(), Array(repeating: ["camera"], count: 5))
        await app.shutdown()
    }

    /// Each step of a guide is a single picture, and only after they have done something.
    func testAGuideNeverStartsIt() async throws {
        let app = try app(NotedHands())
        answer("@guide \"Send it\"\n@circle 60 40 40 20 \"Send\"\nClick Send.\n@until click", "@circle 60 80 40 20 \"Yes\"\nAnd now yes.\n@until said")
        app.ask("How do I send this?")
        try await finish(app)
        XCTAssertNotNil(app.guide.course)
        app.guide.pressed(.next)
        try await eventually("the next step is there") { app.guide.course?.step?.number == 2 && app.phase == .idle }
        XCTAssertEqual(feed.timesWanted, 0)
        XCTAssertEqual(picturesTaken, 2)
        await app.shutdown()
    }

    /// With and without a head start, which looks while the keys are down.
    func testHoldingTheKeysAndLettingGoNeverStartsIt() async throws {
        for hasHeadStart in [true, false] {
            StubAPI.reset()
            StubAPI.answer = ["It is blue."]
            let app = try app(NotedHands(), hasHeadStart: hasHeadStart)
            app.beginListening()
            try await Task.sleep(for: .milliseconds(1700))
            XCTAssertEqual(StubAPI.questions.count, hasHeadStart ? 1 : 0, "asked early")
            XCTAssertEqual(feed.timesWanted, 0)
            app.finishListening()
            try await finish(app)
            XCTAssertEqual(app.lastReply, "It is blue.")
            app.beginListening()
            try await Task.sleep(for: .milliseconds(500))
            app.abandonListening()
            XCTAssertEqual(feed.timesWanted, 0)
            XCTAssertTrue(try whoTookThem().allSatisfy { $0 == ["camera"] })
            await app.shutdown()
        }
    }

    // MARK: - Tasks

    func testItRunsFromTheFirstStepToTheEndOfTheTask() async throws {
        let feed = feed
        let hands = NotedHands(commandTime: .milliseconds(200)) { _ in
            XCTAssertEqual(feed.timesWanted, 1, "it has begun with this step")
        }
        let app = try app(hands)
        answer(Self.twoTurns[0], Self.twoTurns[1])
        app.onAct = { XCTAssertEqual(feed.timesWanted, 0, "and not before") }
        app.ask("Make a new message")
        try await eventually("the task is over") { app.phase == .speaking && !app.isActing && hands.performed.count == 1 && StubAPI.questions.count == 2 }
        try await assertOff("the task, although the voice still talks")
        XCTAssertEqual(app.phase, .speaking)
        try await finish(app)
        XCTAssertEqual(app.lastReply, "Sure. It is there.")
        XCTAssertEqual(try whoTookThem(), [["camera"], ["live"]])
        XCTAssertEqual(feed.timesWanted, 1)
        await app.shutdown()
    }

    /// An early answer that acts is only read after the release, so nothing is watched before that either.
    func testATaskThatWasAskedEarlyIsWatchedAfterTheReleaseOnly() async throws {
        let hands = NotedHands(commandTime: .milliseconds(200))
        let app = try app(hands, hasHeadStart: true)
        answer(Self.twoTurns[0], Self.twoTurns[1])
        app.beginListening()
        try await Task.sleep(for: .milliseconds(1700))
        XCTAssertEqual(StubAPI.questions.count, 1, "Claude has written its first step already")
        XCTAssertEqual([feed.timesWanted, hands.performed.count], [0, 0])
        app.finishListening()
        try await finish(app)
        XCTAssertEqual(app.lastReply, "Sure. It is there.")
        XCTAssertEqual(try whoTookThem(), [["camera"], ["live"]])
        try await assertOff("the task")
        XCTAssertEqual(feed.timesWanted, 1)
        await app.shutdown()
    }

    /// Claude points at a pixel of the camera's picture, and a step of its own has scrolled the page since.
    func testAPixelOfTheQuestionsPictureIsClickedWhereItIsNow() async throws {
        show(try scrolled(by: 0))
        let new = try scrolled(by: 40)
        let hands = NotedHands { [weak self] command in
            guard case .scroll = command else { return }
            DispatchQueue.main.sync { MainActor.assumeIsolated { self?.show(new) } }
        }
        let aims = NotedAims(hands)
        let app = try app(hands, listing: aims)
        answer("@do key cmd+n\n@do wait 0.3\n@do scroll down 3\n@do wait 0.1\n@do click 60 90\n@do done \"It is open.\"")
        app.ask("Open it")
        try await finish(app)
        XCTAssertEqual(app.lastReply, "It is open.")
        XCTAssertEqual(aims.clicks, Array(repeating: PicturePixel(x: 60, y: 50), count: 2), "40 rows further up")
        await app.shutdown()
    }

    // MARK: - Every way in which a task ends

    /// A task that is in the middle of a long step, and watched.
    private func acting(_ replies: String = "Sure.\n@do key a\n@do key b\n") async throws -> (app: AppState, hands: NotedHands) {
        StubAPI.reset()
        show(page)
        let hands = NotedHands(commandTime: .seconds(30))
        let app = try app(hands)
        answer(replies)
        app.ask("Type")
        try await eventually("it acts") { hands.performed.count == 1 }
        try await watching(app)
        return (app, hands)
    }

    func testItEndsWithTheTaskHoweverThatEnds() async throws {
        let ends: [(String, @MainActor (AppState, NotedHands) -> Void)] = [
            ("Stop in the panel", { app, _ in app.cancel() }), ("another question", { app, _ in app.ask("Stop, what color is it?") }),
            ("the word", { app, _ in app.ask("Stop") }),
            ("Escape", { _, hands in hands.watcher.onStop?(.escape) }), ("a locked screen", { app, _ in app.gate.onLock?() }),
            ("Forget conversation", { app, _ in app.clearHistory() }), ("another connection", { app, _ in app.use(.plan) }),
        ]
        for (name, end) in ends {
            let (app, hands) = try await acting()
            end(app, hands)
            try await assertOff(name)
            try await Task.sleep(for: .milliseconds(80))
            XCTAssertEqual([feed.holdCount, hands.performed.count], [0, 1], name)
            await app.shutdown()
        }
        let (app, _) = try await acting()
        await app.shutdown()
        XCTAssertEqual(feed.holdCount, 0, "quitting")
    }

    func testItEndsWhenTheTaskFails() async throws {
        // The connection is lost in the second turn. Then Claude writes nothing that can be done, three times. Then somebody says no.
        for (replies, isLost, yes) in [
            (["@do key a\n", ""], true, true), (["@do key a\n@do clikc e1\n", "@do clikc e1\n", "@do clikc e1\n"], false, true),
            (["@do key a\n@do click e1\n"], false, false),
        ] {
            StubAPI.reset()
            show(page)
            saysYes = yes
            let hands = NotedHands(commandTime: .milliseconds(150))
            let app = try app(hands)
            StubAPI.script(replies.map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
            app.ask("Send it")
            try await eventually("it acts") { hands.performed.count == 1 }
            if isLost { StubAPI.stop = nil }
            try await eventually("it is over", within: 15) { !app.isActing }
            try await assertOff("\(replies)")
            XCTAssertEqual(feed.timesWanted > 0, true)
            await app.shutdown()
        }
    }

    /// Any time, and the task goes on.
    func testItEndsWithTheSwitchAndTheTaskGoesOn() async throws {
        let hands = NotedHands(commandTime: .milliseconds(300))
        let app = try app(hands)
        answer("@do key a\n", "@do key b\n", "@do done \"Typed.\"")
        app.ask("Type")
        try await watching(app)
        XCTAssertTrue(app.isActing)
        app.defaults.set(false, forKey: Switch.watchTasks.rawValue)
        try await assertOff("the switch")
        XCTAssertTrue(app.isActing)
        try await finish(app)
        XCTAssertEqual(app.lastReply, "Typed.")
        XCTAssertEqual(hands.performed.count, 2)
        XCTAssertEqual(try whoTookThem(), [["camera"], ["camera"], ["camera"]])
        XCTAssertEqual(feed.timesWanted, 1, "and it does not come back")
        await app.shutdown()
    }

    /// In the menu bar. That is a Stop, not a mistake, and nothing may look at the screen after it.
    func testItEndsTheTaskWhenThePersonEndsTheRecording() async throws {
        let hands = NotedHands(commandTime: .milliseconds(300))
        let app = try app(hands)
        answer("Sure.\n@do key cmd+n\n", "@do key cmd+s\n")
        app.ask("Make a new message")
        try await watching(app)
        let before = picturesTaken
        feed.fail(.endedByUser)
        try await eventually("it stopped") { app.phase == .idle }
        XCTAssertEqual(app.notice, "Stopped. Part of it is done.")
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual([hands.performed.count, StubAPI.questions.count, picturesTaken], [1, 1, before])
        XCTAssertEqual(app.phase, .idle)
        try await assertOff("the end of the recording")
        await app.shutdown()
    }

    // MARK: - Without it

    /// Off, or when there is no feed, or one that does not work: the same requests, the same steps and the same pictures.
    func testWithTheSwitchOffOrWithoutAFeedTasksWorkAsBefore() async throws {
        XCTAssertTrue(Switch.watchTasks.isOnAtFirst)
        XCTAssertEqual(Switch.watchTasks.title, "Watch the screen during tasks")
        XCTAssertEqual(Switch.watchTasks.tip(in: try settings())?.contains("macOS shows that the screen is shared"), true, "nobody should wonder about the sign")
        var asked: [[String]] = []
        for (hasFeed, isOn, problem) in [
            (false, true, nil), (true, false, nil), (true, true, LiveFeedError.failed("no stream")), (true, true, .notAllowed),
        ] {
            StubAPI.reset()
            show(page)
            feed.fail(problem)
            let hands = NotedHands(commandTime: .milliseconds(100))
            let app = try app(hands, hasFeed: hasFeed)
            app.defaults.set(isOn, forKey: Switch.watchTasks.rawValue)
            answer("Sure.\n@do key cmd+n\n@do click e1\n", "@do click 60 40\n", "@do done \"It is there.\"")
            app.ask("Make a new message")
            try await finish(app)
            XCTAssertEqual(app.lastReply, "Sure. It is there.")
            XCTAssertEqual(hands.performed.count, 3)
            XCTAssertEqual(hands.reads, 3)
            asked.append(try StubAPI.questions.map { try XCTUnwrap(StubAPI.body(of: $0)) })
            XCTAssertEqual(feed.holdCount, 0)
            await app.shutdown()
        }
        XCTAssertEqual(asked[0].count, 3)
        for other in asked.dropFirst() { XCTAssertTrue(other == asked[0], "to the last byte") }
    }

    func testTheCameraGoesOnWhenItBreaksDownInTheMiddle() async throws {
        let hands = NotedHands(commandTime: .milliseconds(200))
        let app = try app(hands)
        answer("@do key a\n", "@do key b\n", "@do done \"Typed.\"")
        app.ask("Type")
        try await watching(app)
        feed.fail(.failed("the stream broke"))
        try await finish(app)
        XCTAssertEqual(app.lastReply, "Typed.")
        XCTAssertEqual(try whoTookThem(), [["camera"], ["camera"], ["camera"]])
        try await assertOff("the failure")
        await app.shutdown()
    }

    /// A step scrolls the page, the live look after it fails, and Claude points at a pixel of the camera's picture. What the live view knew
    /// is only what the page looked like before that.
    func testAPixelOfTheCamerasPictureIsClickedWhereItIs() async throws {
        show(try scrolled(by: 0))
        let new = try scrolled(by: 40)
        let hands = NotedHands { [weak self, feed] command in
            guard case .scroll = command else { return }
            DispatchQueue.main.sync { MainActor.assumeIsolated { self?.show(new) } }
            feed.fail(.failed("one picture"), frames: 1)
        }
        let aims = NotedAims(hands)
        let app = try app(hands, listing: aims)
        answer("@do key cmd+n\n@do wait 0.3\n@do scroll down 3\n", "@do click 60 40\n@do done \"It is open.\"")
        app.ask("Open it")
        try await finish(app)
        XCTAssertEqual(try whoTookThem(), [["camera"], ["camera"]])
        XCTAssertEqual(aims.clicks, Array(repeating: PicturePixel(x: 60, y: 40), count: 2), "as Claude wrote it")
        XCTAssertEqual(feed.timesWanted, 1)
        await app.shutdown()
    }

    // MARK: - One after the other

    /// The first task is still being talked about when the second one begins. Each is watched on its own.
    func testTwoTasksInARow() async throws {
        let hands = NotedHands(commandTime: .milliseconds(150))
        let aims = NotedAims(hands)
        let app = try app(hands, listing: aims)
        answer("@do key a\n", "@do done \"That took quite a while, but now it is there.\"", "@do key b\n@do click 60 40\n", "@do done \"It is open.\"")
        app.ask("Type")
        try await eventually("it talks") { app.phase == .speaking && !app.isActing }
        try await assertOff("the first task")
        show(try scrolled(by: 24))
        app.ask("Open it")
        try await finish(app)
        XCTAssertEqual(app.lastReply, "It is open.")
        XCTAssertEqual(try whoTookThem(), [["camera"], ["live"], ["camera"], ["live"]])
        XCTAssertEqual(aims.clicks, Array(repeating: PicturePixel(x: 60, y: 40), count: 2), "nothing has moved since the second question")
        try await assertOff("the second task")
        XCTAssertEqual(feed.timesWanted, 2)
        await app.shutdown()
    }

    /// The question's pictures and the live ones have to be of the same size on every Mac, or no pixel of one is a place in the other.
    func testPicturesHaveAnEvenNumberOfPixelsOnEachSide() {
        for (width, height) in [(3600, 2338), (3024, 1964), (3456, 2234), (2940, 1912), (2560, 1440), (3420, 2214), (1511, 981), (1080, 1920)] {
            let native = PixelSize(width: width, height: height)
            let (usual, exact) = (ScreenCapture.pictureSize(for: native), ImageSizing.claudeSize(for: native, maxEdge: 1600))
            XCTAssertEqual([usual.width % 2, usual.height % 2], [0, 0])
            XCTAssertTrue((0...1).contains(exact.width - usual.width) && (0...1).contains(exact.height - usual.height))
            XCTAssertEqual(ScreenCapture.pictureSize(for: native, maxEdge: 2576), ImageSizing.claudeSize(for: native, maxEdge: 2576))
        }
    }
}
