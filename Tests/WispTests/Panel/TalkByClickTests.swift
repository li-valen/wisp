import WispCore
import XCTest
@testable import Wisp

/// Whole questions that begin with a click on the microphone in the panel. The panel stays open, because the next click belongs there.
@MainActor
final class TalkByClickTests: EarlyTestCase {
    private func talk(_ app: AppState, for milliseconds: Int = 700) async throws {
        app.clickMicrophone()
        try await pass(milliseconds)
    }

    private func opened(_ app: AppState) -> AppState {
        app.isPanelOpen = true
        return app
    }

    // MARK: - From the first click to the answer

    func testAClickListensAtOnceAndTheNextOneAsks() async throws {
        let app = opened(try app(isOn: false))
        var closed = 0
        app.onHold = { closed += 1 }
        app.clickMicrophone()
        XCTAssertEqual(app.phase, .listening)
        XCTAssertTrue(app.isTalking)
        XCTAssertEqual(ears.microphones.count, 1, "The microphone opens with the click")
        XCTAssertEqual(app.typed.calls, 1, "Return is heard by the question field")
        try await pass(700)
        app.clickMicrophone()
        XCTAssertEqual(app.phase, .thinking)
        XCTAssertFalse(app.isTalking)
        try await finish(app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(app.conversation.exchanges.map(\.user), ["where do I find the chart button?"])
        XCTAssertEqual(closed, 0, "The keys close the panel, and a click on it does not")
        XCTAssertTrue(app.isPanelOpen)
        await app.shutdown()
    }

    func testReturnAsksAndLeavesWhatIsTypedAlone() async throws {
        let app = opened(try app(isOn: false))
        app.typed.text = "half a question"
        try await talk(app)
        XCTAssertTrue(app.endTalk())
        try await finish(app)
        XCTAssertEqual(app.conversation.exchanges.map(\.user), ["where do I find the chart button?"])
        XCTAssertEqual(app.typed.text, "half a question")
        XCTAssertFalse(app.endTalk(), "Return belongs to the field again")
        await app.shutdown()
    }

    /// Otherwise a double click would begin and end at once.
    func testADoubleClickListens() async throws {
        let app = opened(try app(isOn: false))
        app.clickMicrophone()
        try await pass(100)
        app.clickMicrophone()
        XCTAssertTrue(app.isTalking)
        XCTAssertEqual(ears.microphones.count, 1)
        await app.shutdown()
    }

    func testItStopsAnAnswerAtOnce() async throws {
        answer("The first answer goes on and on. It has a second sentence. And a third one, which is much longer than that.", "The second.")
        let app = opened(try app(isOn: false))
        app.ask("Tell me")
        try await eventually("it talks") { app.phase == .speaking }
        app.clickMicrophone()
        XCTAssertEqual(app.phase, .listening)
        XCTAssertNotNil(app.paused, "It is silent, and over as soon as the words are a question")
        let said = heard.all
        try await pass(700)
        app.clickMicrophone()
        try await finish(app)
        XCTAssertEqual(heard.all, said + ["The second."])
        XCTAssertEqual(app.lastReply, "The second.")
        await app.shutdown()
    }

    // MARK: - Ending it without a question

    private func assertDropped(_ app: AppState, line: UInt = #line) async throws {
        XCTAssertFalse(app.isTalking, line: line)
        XCTAssertEqual(app.phase, .idle, line: line)
        XCTAssertNotNil(ears.microphones.last?.stoppedAt, "The microphone is closed", line: line)
        try await pass(500)
        XCTAssertEqual(StubAPI.questions.count, 0, line: line)
        XCTAssertEqual(app.phase, .idle, line: line)
    }

    func testEscapeDropsItAndKeepsThePanel() async throws {
        let app = opened(try app())
        try await talk(app)
        XCTAssertTrue(app.dropTalk())
        try await assertDropped(app)
        XCTAssertTrue(app.isPanelOpen)
        XCTAssertFalse(app.dropTalk(), "The next Escape closes the panel")
        await app.shutdown()
    }

    func testClosingThePanelDropsIt() async throws {
        let app = opened(try app())
        try await talk(app)
        app.isPanelOpen = false
        try await assertDropped(app)
        await app.shutdown()
    }

    func testALockDropsIt() async throws {
        let app = opened(try app())
        try await talk(app)
        app.macWasLocked()
        try await assertDropped(app)
        await app.shutdown()
    }

    func testSleepDropsIt() async throws {
        let app = opened(try app())
        app.connectShortcut()
        try await talk(app)
        app.gate.onSleep?()
        try await assertDropped(app)
        await app.shutdown()
    }

    func testATalkThatIsForgottenEndsByItself() async throws {
        let app = opened(try app(""))
        app.handsFree.timing.forgotten = .milliseconds(700)
        try await talk(app, for: 400)
        XCTAssertTrue(app.isTalking)
        try await pass(600)
        XCTAssertEqual(app.notice, AppState.wordsForForgottenTalk)
        try await assertDropped(app)
        await app.shutdown()
    }

    /// Each word gives it all of the time again, however long they talk.
    func testATalkInWhichWordsKeepComingGoesOn() async throws {
        let app = opened(try app(isOn: false))
        ears.script.timedWords = (0 ..< 8).map { .init("word\($0)", 300 * $0 ... 300 * $0 + 200) }
        app.handsFree.timing.forgotten = .milliseconds(1_000)
        try await talk(app, for: 2_600)
        XCTAssertTrue(app.isTalking)
        try await pass(1_500)
        try await assertDropped(app)
        await app.shutdown()
    }

    /// What is written about a silent room is no word of anybody's.
    func testGuessesDoNotKeepItOpen() async throws {
        let app = opened(try app(isOn: false))
        ears.script.timedWords = (0 ..< 8).map { .init("word\($0)", 300 * $0 ... 300 * $0 + 200) }
        ears.script.certainty = 0.3
        app.handsFree.timing.forgotten = .milliseconds(1_000)
        try await talk(app, for: 1_500)
        try await assertDropped(app)
        await app.shutdown()
    }

    func testAMessageFromBeforeIsThereAgain() async throws {
        let app = opened(try app())
        app.fail("The connection was lost.")
        try await talk(app)
        app.dropTalk()
        XCTAssertEqual(app.phase, .failed("The connection was lost."))
        await app.shutdown()
    }

    func testWithoutWordsItSaysHowItWorks() async throws {
        let app = opened(try app("", isOn: false))
        try await talk(app)
        app.clickMicrophone()
        try await eventually("it says so") { app.phase == .failed("Wisp did not hear any words. Click the microphone, talk, and click it again.") }
        await app.shutdown()
    }

    // MARK: - The head start

    /// The click that ends it is counted by macOS like any other, and says nothing about the screen.
    func testTheHeadStartWorksAsInAHold() async throws {
        let app = opened(try app())
        mac.inputs += 1
        app.clickMicrophone()
        try await pass(Self.longHold)
        XCTAssertEqual(StubAPI.questions.count, 1, "It went out while the person was talking")
        XCTAssertEqual(app.lastReply, "")
        mac.inputs += 1
        app.clickMicrophone()
        try await finish(app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(app.headStart.record.right, 1)
        XCTAssertEqual(app.lastReply, "From the API.")
        await app.shutdown()
    }

    /// While the keys are held, another key means another app's shortcut. Here it is Return, or somebody who types in the panel.
    func testAKeyCostsNoHeadStartEither() async throws {
        let app = opened(try app())
        app.clickMicrophone()
        try await pass(Self.longHold)
        XCTAssertEqual(StubAPI.questions.count, 1)
        mac.keyPresses += 1
        try await pass(300)
        app.endTalk()
        try await finish(app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(app.headStart.record.right, 1)
        await app.shutdown()
    }

    func testAClickElsewhereStillMeansAnotherScreen() async throws {
        let app = opened(try app())
        app.clickMicrophone()
        try await pass(Self.longHold)
        XCTAssertEqual(StubAPI.questions.count, 1)
        mac.inputs += 2
        app.clickMicrophone()
        try await finish(app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertEqual(app.headStart.record.screenChanged, 1)
        await app.shutdown()
    }

    /// A key that is no part of the shortcut still ends a hold, also after a click.
    func testTheNextHoldIsLikeAnyOther() async throws {
        let app = opened(try app())
        try await talk(app)
        app.dropTalk()
        app.beginListening()
        try await pass(200)
        mac.keyPresses += 1
        try await pass(Self.longHold)
        XCTAssertEqual(StubAPI.questions.count, 0, "This is another app's shortcut")
        app.abandonListening()
        await app.shutdown()
    }

    // MARK: - Pointing meanwhile

    /// The pointer has to come back to the microphone. That way is no mark.
    func testTheWayToTheMicrophoneAndBackMarksNothing() {
        let microphone = CGPoint(x: 1290, y: 700), thing = CGPoint(x: 420, y: 520)
        for seconds in [0.25, 0.5, 1] {
            for rest in [0, 0.3, 2.0] {
                let way = ScriptedPointer([
                    .rest(at: microphone, seconds: 0.4), .to(thing, from: microphone, seconds: seconds), .rest(at: thing, seconds: rest),
                    .to(microphone, from: thing, seconds: seconds), .rest(at: microphone, seconds: 0.3),
                ])
                let samples = stride(from: 0, through: way.seconds, by: 1 / 60).map { PointerSample(way.place(after: $0), at: $0) }
                var finder = PointerMarkFinder()
                let marks = samples.compactMap { finder.feed($0) } + [finder.finish()].compactMap { $0 }
                XCTAssertEqual(marks.count, 0, "\(seconds) s there, \(rest) s of rest")
            }
        }
    }
}

/// How the microphone in the panel and the keys get along.
@MainActor
final class TalkAndKeysTests: ShortcutAppCase {
    private func open(_ app: AppState) async throws {
        app.isPanelOpen = true
        app.clickMicrophone()
        try await Task.sleep(for: .milliseconds(500))
    }

    /// Whoever talks already and holds the keys as well is still asking one question, and it ends when they let go.
    func testTheKeysEndWhatAClickBegan() async throws {
        let app = try app()
        var closed = 0
        app.onHold = { closed += 1 }
        try await open(app)
        fake.play([.hold([.control, .option])], on: app.gate.hotkey)
        XCTAssertTrue(app.isTalking)
        try await Task.sleep(for: .milliseconds(400))
        fake.play([.hold([])], on: app.gate.hotkey)
        XCTAssertEqual(app.phase, .thinking)
        try await eventually("it was answered") { app.lastReply == "From the API." && app.phase == .idle }
        XCTAssertEqual(ears.microphones.count, 1, "Nothing that was said is lost")
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(closed, 0)
        await app.shutdown()
    }

    /// With a single key, a quick tap is no hold. It ends a talk all the same.
    func testATapOfASingleKeyAsksToo() async throws {
        try settings().set(try JSONEncoder().encode(TalkShortcut.rightOption), forKey: ShortcutStore.defaultsKey)
        let app = try app()
        try await open(app)
        fake.play([.hold(.rightOption), .wait(80), .hold([])], on: app.gate.hotkey)
        XCTAssertEqual(app.phase, .thinking)
        try await eventually("it was answered") { app.lastReply == "From the API." && app.phase == .idle }
        await app.shutdown()
    }

    /// Control, Option and an arrow move a window. That is no reason to stop listening.
    func testAnotherAppsShortcutDoesNotEndIt() async throws {
        let app = try app()
        try await open(app)
        fake.play([.hold([.control, .option]), .type, .wait(200), .hold([])], on: app.gate.hotkey)
        XCTAssertTrue(app.isTalking)
        XCTAssertEqual(app.phase, .listening)
        app.dropTalk()
        await app.shutdown()
    }

    /// With the keys, the reason waits for the release, because they may be for another app. A click is meant for Wisp.
    func testWhatIsMissingIsSaidAtOnce() async throws {
        let app = try app(permissions: PermissionReader(screen: { true }, microphone: { false }, speech: { true }, accessibility: { true }))
        app.isPanelOpen = true
        app.clickMicrophone()
        XCTAssertFalse(app.isTalking)
        XCTAssertEqual(app.phase, .failed("Wisp cannot hear you yet. Allow Microphone and Speech Recognition in the Wisp panel."))
        XCTAssertEqual(ears.microphones.count, 0)
        app.isPanelOpen = false
        await app.shutdown()
    }
}
