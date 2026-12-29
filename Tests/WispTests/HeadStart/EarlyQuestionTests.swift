import HeadStartCore
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Questions that go out before the keys are up: when they do, and what becomes of their answers.
@MainActor
final class EarlyQuestionTests: EarlyTestCase {
    /// Everything that an answer can do, at the start of it.
    private static let busyAnswer = """
    Sure, here it is.
    @circle 100 100 80 40 "Here"
    @board flow "Mail"
    @node a "Write" start
    @point 200 200 "There"
    @do key cmd+n
    @do click e1 sends
    @do done "It is there."
    """

    private func assertUntouched(_ app: AppState, line: UInt = #line) {
        XCTAssertEqual(app.phase, .listening, line: line)
        XCTAssertEqual(heard.all, [], "nothing said", line: line)
        XCTAssertEqual(app.drawings.boards.count, 0, "nothing drawn", line: line)
        XCTAssertFalse(app.drawings.screens.hasMarks, line: line)
        XCTAssertFalse(app.drawings.hasPointed, line: line)
        XCTAssertEqual(app.shelf.entries, [], line: line)
        XCTAssertEqual(app.lastReply, "", line: line)
        XCTAssertEqual(app.conversation.exchanges, [], line: line)
        XCTAssertFalse(app.hasMemory, line: line)
        XCTAssertNil(app.draft, line: line)
        XCTAssertNil(app.notice, line: line)
        XCTAssertFalse(app.isActing, line: line)
        XCTAssertEqual(hands.performed, [], "no step", line: line)
        XCTAssertEqual(riskQuestions, 0, line: line)
    }

    // MARK: - A page

    /// It comes up while they still talk, once, and what Claude is asked about is the screen with it.
    func testAPageThatTheyHaveNamedIsThereBeforeTheyAreDone() async throws {
        let app = try app("open Overleaf and compile my thesis")
        answer("It is compiling.")
        try await hold(app) { XCTAssertEqual(hands.openedEarly, ["https://overleaf.com"]) }
        XCTAssertEqual(hands.openedEarly.count, 1)
        XCTAssertEqual(mac.opened, [])
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testNoPageComesUpForAnythingElse() async throws {
        for words in ["open Overleaf and search for my thesis", "how do I open Overleaf and compile it", "open Overleaf and no wait", "open Google Maps and tell me the way"] {
            let app = try app(words)
            answer("Sure.")
            try await hold(app)
            XCTAssertEqual(hands.openedEarly, [], words)
            await app.shutdown()
            forgetQuestions()
        }
    }

    func testNoPageComesUpWithTheSwitchOff() async throws {
        let app = try app("open Overleaf and compile my thesis", isOn: false)
        answer("Sure.")
        try await hold(app)
        XCTAssertEqual(hands.openedEarly, [])
        await app.shutdown()
    }

    // MARK: - Right ones

    func testAnEarlyAnswerHasNoEffectAtAllBeforeTheKeysAreUp() async throws {
        let app = try app("make a new message in Mail")
        answer(Self.busyAnswer)
        var acts = 0, points = 0
        app.onAct = { acts += 1 }
        app.onPoint = { _ in points += 1 }
        try await hold(app, for: 2500) {
            XCTAssertEqual(StubAPI.questions.count, 1, "It was asked, and all of the answer has been here for a second")
            assertUntouched(app)
            XCTAssertEqual([acts, points], [0, 0])
        }
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(app.headStart.record.right, 1)
        XCTAssertEqual(hands.performed.count, 1, "cmd+n, and not the click that sends")
        XCTAssertEqual(riskQuestions, 1, "Early or not, nothing is sent without asking")
        XCTAssertEqual([acts, points], [1, 0], "The step changes the screen before the voice comes to the marks, so none of them is drawn")
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["Mail"])
        XCTAssertEqual(heard.all.first, "Sure, here it is.")
        await app.shutdown()
    }

    /// The person let go in the middle, spoke on, or meant another app. The answer had everything in it.
    func testAWrongEarlyAnswerIsNeverSeen() async throws {
        let app = try app("make a new message in Mail")
        answer(Self.busyAnswer, "The blue one.")
        try await hold(app) {
            XCTAssertEqual(StubAPI.questions.count, 1)
            mac.front = "2/9"
        }
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertEqual(heard.all, ["The blue one."])
        XCTAssertEqual(hands.performed, [])
        XCTAssertEqual(app.drawings.boards.count, 0)
        XCTAssertEqual(app.shelf.entries, [])
        XCTAssertEqual(app.conversation.exchanges, [Exchange(user: "make a new message in Mail", assistant: "The blue one.")])
        XCTAssertEqual([app.headStart.record.right, app.headStart.record.screenChanged], [1, 1], "The second went out while the words were checked")
        await app.shutdown()
    }

    /// The keys go up right after the last word, before its text is there. The recognizer needs another second to be sure of it.
    func testAfterAFastReleaseItIsAskedBeforeTheTranscriptIsFinal() async throws {
        let app = try app()
        ears.script.finalLag = .milliseconds(900)
        app.beginListening()
        try await pass(600)
        XCTAssertEqual(StubAPI.questions.count, 0)
        app.finishListening()
        try await eventually("it was asked") { StubAPI.questions.count == 1 }
        XCTAssertEqual(app.lastReply, "")
        try await finish(app)
        XCTAssertEqual(app.lastReply, "From the API.")
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(app.headStart.record.right, 1)
        await app.shutdown()
    }

    func testTheAnswerIsRememberedWithTheWordsThatWereSent() async throws {
        let app = try app()
        try await hold(app)
        XCTAssertEqual(app.conversation.exchanges, [Exchange(user: "where do I find the chart button", assistant: "From the API.")])
        XCTAssertTrue(app.hasMemory)
        await app.shutdown()
    }

    // MARK: - Words

    func testADifferentFinalTranscriptIsAskedAnew() async throws {
        let app = try app("do delete the draft I wrote")
        ears.script.finalText = "Don't delete the draft I wrote."
        ears.script.finalLag = .milliseconds(20)
        answer("Deleting it.\n@do key cmd+n\n", "All right, it stays.")
        app.beginListening()
        try await pass(Self.longHold)
        XCTAssertEqual(StubAPI.questions.count, 1)
        ears.recognitions.first?.endAudio()  // or the live text counts as final after such a pause
        try await pass(100)
        app.finishListening()
        try await finish(app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertEqual(heard.all, ["All right, it stays."])
        XCTAssertEqual(hands.performed, [])
        XCTAssertEqual(app.headStart.record.wordsChanged, 1)
        await app.shutdown()
    }

    /// The meter calls everything a voice here: a soft one in a silent room, and one in a cafe.
    func testASoftVoiceOrALoudRoomOnlyDelaysTheEarlyQuestion() async throws {
        for (voice, room) in [(-45.0, -55.0), (-26, -36)] {
            StubAPI.reset()
            let app = try app()
            (ears.script.voice, ears.script.room) = (voice, room)
            app.beginListening()
            try await pass(2200)
            XCTAssertEqual(StubAPI.questions.count, 1, "\(voice), \(room)")
            app.cancel()
            await app.shutdown()
        }
    }

    // MARK: - Before a question

    /// macOS may show a sign for every picture, and these keys also start other apps' shortcuts.
    func testAQuickTapTakesNoPictureAndSendsNothing() async throws {
        let app = try app()
        ears.script.timedWords = [.init("where is the chart button", 0 ... 20)]
        ears.script.wordLag = .milliseconds(20)
        app.beginListening()
        try await pass(330)
        app.abandonListening()
        try await pass(1200)
        XCTAssertEqual(mac.picturesTaken, 0)
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(app.headStart.record, GuessRecord())
        await app.shutdown()
    }

    func testAShortQuestionOnlyTakesThePictureOfTheRelease() async throws {
        let app = try app("what is this")
        try await hold(app) { XCTAssertEqual(mac.picturesTaken, 0) }
        XCTAssertEqual(mac.picturesTaken, 1)
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// macOS asks something before the first picture of all. That must not come up in the middle of a sentence.
    func testTheFirstPictureOfAllIsNeverTakenEarly() async throws {
        hasTakenPictures = false
        let app = try app()
        try await hold(app) { XCTAssertEqual([mac.picturesTaken, StubAPI.questions.count], [0, 0]) }
        try await hold(app) { XCTAssertEqual(StubAPI.questions.count, 2) }
        await app.shutdown()
    }

    /// Whoever watches the keys says so up to 200 ms later.
    func testNothingGoesOutOnceAnotherKeyIsDown() async throws {
        let app = try app()
        app.beginListening()
        try await pass(600)
        mac.keyPresses += 1
        try await pass(1500)
        XCTAssertEqual([mac.picturesTaken, StubAPI.questions.count], [0, 0])
        app.abandonListening()
        await app.shutdown()
    }

    func testAnotherAppsShortcutTakesBackAnEarlyQuestion() async throws {
        let app = try app("make a new message in Mail")
        answer(Self.busyAnswer)
        app.beginListening()
        try await pass(Self.longHold)
        XCTAssertEqual(StubAPI.questions.count, 1)
        app.abandonListening()
        try await pass(300)
        XCTAssertEqual(app.phase, .idle)
        XCTAssertEqual(heard.all, [])
        XCTAssertEqual(hands.performed, [])
        XCTAssertEqual(app.conversation.exchanges, [])
        XCTAssertEqual(app.headStart.record.abandoned, 1)
        await app.shutdown()
    }

    func testThereAreAtMostTwoInAHold() async throws {
        let app = try app()
        ears.script.timedWords = [
            .init("where do I find this", 0 ... 200), .init("chart", 1000 ... 1100), .init("button", 2000 ... 2100), .init("today", 3000 ... 3100),
        ]
        try await hold(app, for: 4200) { XCTAssertEqual(StubAPI.questions.count, 2) }
        XCTAssertEqual(StubAPI.questions.count, 3)
        XCTAssertEqual(app.headStart.record.wordsChanged, 2)
        await app.shutdown()
    }

    // MARK: - Failures

    /// The question itself is tried again. An early one would only double that.
    func testAnAPIThatIsFullIsAskedEarlyOnlyOnce() async throws {
        let app = try app(session: ScriptedAPI.session { _ in .init(status: 529) })
        app.beginListening()
        try await pass(2600)
        XCTAssertEqual(ScriptedAPI.questions, 1)
        XCTAssertFalse(app.headStart.record.mayGuess)
        app.cancel()
        await app.shutdown()
    }

    /// The connection breaks after the keys went up and before the first word. The person never hears of it.
    func testAnEarlyQuestionThatFailsAfterTheReleaseIsAskedAgain() async throws {
        let app = try app(session: ScriptedAPI.session { $0 == 1 ? .init(status: 529, delay: .milliseconds(900)) : .init() })
        app.beginListening()
        try await pass(1300)
        XCTAssertEqual(ScriptedAPI.questions, 1)
        app.finishListening()
        try await finish(app)
        XCTAssertEqual(ScriptedAPI.questions, 2)
        XCTAssertEqual(app.lastReply, "From the API.")
        await app.shutdown()
    }

    /// A refusal is an answer. Asking again would only cost the same once more.
    func testARefusalIsNotAskedTwice() async throws {
        let app = try app()
        StubAPI.stop = "refusal"
        app.beginListening()
        try await pass(Self.longHold)
        app.finishListening()
        try await eventually("it was refused") { app.phase == .failed(ClaudeError.refused.localizedDescription) }
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(app.conversation.exchanges, [])
        await app.shutdown()
    }

    /// The answer before is only paused for the first moment of a press, so it can still fail in it.
    func testAFailingAnswerDoesNotEndTheHeadStartOfTheNextQuestion() async throws {
        let app = try app(session: ScriptedAPI.session { $0 == 1 ? .init(status: 400, delay: .milliseconds(250)) : .init() })
        app.ask("Where is Save?")
        try await eventually("it waits for the answer") { ScriptedAPI.questions == 1 }
        app.beginListening()
        try await eventually("the old answer failed") { if case .failed = app.phase { true } else { false } }
        try await pass(Self.longHold)
        XCTAssertEqual(ScriptedAPI.questions, 2)
        app.finishListening()
        try await finish(app)
        XCTAssertEqual(ScriptedAPI.questions, 2)
        XCTAssertEqual(app.headStart.record.right, 1)
        await app.shutdown()
    }

    // MARK: - One question after the other

    /// The keys go down for a moment, as for another app's shortcut, while the last question is still being turned into text.
    func testATapDoesNotEndTheQuestionBeforeIt() async throws {
        let app = try app()
        ears.script.finalLag = .milliseconds(600)
        app.beginListening()
        try await pass(700)
        app.finishListening()
        try await pass(100)
        app.beginListening()
        try await pass(80)
        app.finishListening()
        try await finish(app)
        XCTAssertEqual(app.lastReply, "From the API.")
        await app.shutdown()
    }

    func testTheNextQuestionKnowsTheAnswerThatCameEarly() async throws {
        let app = try app()
        answer("In the toolbar.", "Next to it.")
        try await hold(app)
        try await hold(app, "and where is the other one")
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertEqual(try sent(1).earlier.count, 2)
        XCTAssertEqual(app.headStart.record.right, 2)
        await app.shutdown()
    }

    // MARK: - The switch and the counters

    func testSwitchedOffNothingHappensBeforeTheRelease() async throws {
        mac.apps = [AppName(name: "Notes", isRunning: true)]
        let app = try app("open Notes and write a list", isOn: false)
        XCTAssertFalse(app.isHeadStartOn)
        try await hold(app) {
            XCTAssertEqual([StubAPI.questions.count, mac.picturesTaken, hands.reads], [0, 0, 0])
            XCTAssertEqual(mac.opened, [])
        }
        XCTAssertEqual([StubAPI.questions.count, mac.picturesTaken, hands.reads], [1, 1, 1])
        XCTAssertEqual(app.headStart.record, GuessRecord())
        await app.shutdown()
    }

    func testTheSwitchIsOnAtFirstAndCountsFromTheNextHold() async throws {
        XCTAssertTrue(Switch.headStart.isOnAtFirst)
        let app = try app()
        XCTAssertTrue(app.isHeadStartOn)
        app.defaults.set(false, forKey: Switch.headStart.rawValue)
        try await hold(app) { XCTAssertEqual(StubAPI.questions.count, 0) }
        app.defaults.set(true, forKey: Switch.headStart.rawValue)
        try await hold(app) { XCTAssertEqual(StubAPI.questions.count, 2) }
        await app.shutdown()
    }

    func testAMacThatNobodyWatchesHasNoHeadStart() throws {
        let app = AppState(connector: Connector(setup: try setup(), defaults: try settings()), senses: Senses(
            permissions: Permissions(defaults: try settings(), reader: .allGranted), dictation: Dictation(ears: ears),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() })
        ), defaults: try settings())
        XCTAssertNil(app.early.mac, "no test ever opens an app or looks at the real pointer because it forgot to replace it")
        XCTAssertFalse(app.isHeadStartOn)
    }

    /// Whoever moves on in mid-sentence all the time gets no early questions for a while, also after the next launch.
    func testTheBackOffOutlivesALaunch() async throws {
        var record = GuessRecord()
        for _ in 0 ..< 6 { record = record.adding(.wordsChanged, spent: TokenCount(input: 5000, output: 100)).judging([.wordsChanged]) }
        XCTAssertFalse(record.mayGuess)
        try record.save(in: try settings())
        let app = try app()
        try await hold(app) { XCTAssertEqual([StubAPI.questions.count, mac.picturesTaken], [0, 0]) }
        XCTAssertEqual(app.headStart.record.rest, 9)
        XCTAssertEqual(try GuessRecord.saved(in: try settings()).rest, 9)
        await app.shutdown()
    }
}
