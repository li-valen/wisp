import Combine
import os
import SwiftUI
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Whole questions with the sound off, with the switch off and with the voice on. Claude and every sense are made up.
@MainActor
final class WrittenQuestionTests: PlanTestCase {
    private let isMuted = OSAllocatedUnfairLock(initialState: false)
    private let heard = OSAllocatedUnfairLock(initialState: [String]())
    /// Every slip that stood beside the ember, in order.
    private var slips: [WrittenVoice.Slip] = []
    private var written: [String] { slips.filter { !$0.isQuestion }.map { $0.text.lines.joined(separator: " ") } }
    private var asked: [String] { slips.filter(\.isQuestion).map { $0.text.lines.joined(separator: " ") } }

    override func setUp() async throws {
        StubAPI.reset()
        SilentSynthesizer.onSpeak = { [heard] sentence in heard.withLock { $0 += [sentence] } }
        slips = []
    }

    override func tearDown() async throws {
        SilentSynthesizer.onSpeak = nil
        StubAPI.reset()
        try await super.tearDown()
    }

    private func app(isMuted muted: Bool = false, hearing script: SpokenScript = SpokenScript(), hands: NotedHands? = nil) throws -> AppState {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        isMuted.withLock { $0 = muted }
        var senses = Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: ScriptedEars(script)),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { CGPoint(x: 700, y: 500) }),
            drawings: Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) }), clipboard: Clipboard(write: { _ in true }),
            hearing: Hearing { [isMuted] in isMuted.withLock { $0 } }
        )
        if let hands { senses.hands = { hands.tools } }
        let app = AppState(connector: connector, senses: senses, defaults: defaults)
        app.speaker.paper.$slip.compactMap { $0 }.sink { [weak self] in self?.slips += [$0] }.store(in: &watching)
        return app
    }

    private var watching: Set<AnyCancellable> = []
    private var spoken: [String] { heard.withLock { $0 } }

    private func finish(_ app: AppState) async throws {
        try await eventually("it was answered", within: 20) {
            if case let .failed(reason) = app.phase { XCTFail(reason); return true }
            return app.phase == .idle
        }
    }

    private func talk(_ app: AppState) async throws {
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
    }

    // MARK: Nobody can hear it

    func testMutedNothingReachesTheVoiceAndEverythingThePaper() async throws {
        let app = try app(isMuted: true)
        StubAPI.answer = ["Open the File menu. ", "Then choose Export."]
        app.ask("How do I export this?")
        try await finish(app)
        XCTAssertEqual(written, ["Open the File menu.", "Then choose Export."])
        XCTAssertEqual(spoken, [])
        XCTAssertEqual(app.lastReply, "Open the File menu. Then choose Export.")
        XCTAssertEqual(app.conversation.exchanges.map(\.assistant), [app.lastReply], "Claude hears nothing of it")
        await app.shutdown()
    }

    func testTheMarksCountFromTheLastSentenceThatWasRead() async throws {
        let app = try app(isMuted: true)
        let clock = ManualClock()
        app.drawings.clock = clock
        StubAPI.answer = ["@circle 800 450 100 50 \"Here\"\nIt is the round one. Click it once."]
        app.ask("Where is Save?")
        try await eventually("the first one is being read") { written.count == 1 }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(clock.sleeping, 0, "Nothing counts while there is something to read")
        XCTAssertEqual(app.phase, .speaking)
        try await finish(app)
        XCTAssertEqual(written.count, 2)
        try await eventually("they count now") { clock.sleeping == 1 }
        XCTAssertTrue(app.drawings.screens.hasMarks)
        clock.advance(by: .seconds(20))
        try await eventually("they are gone") { !app.drawings.screens.hasMarks }
        await app.shutdown()
    }

    func testTheSwitchWritesWithTheSoundOn() async throws {
        let app = try app()
        app.defaults.set(false, forKey: Switch.speakAnswers.rawValue)
        app.ask("Where is Save?")
        try await finish(app)
        XCTAssertEqual(written, ["From the API."])
        XCTAssertEqual(spoken, [])
        await app.shutdown()
    }

    func testMutingInTheMiddleGoesOnInWriting() async throws {
        let app = try app()
        StubAPI.answer = ["Open the File menu, which is at the very top. Then choose Export and pick a folder for it. Then you are done with all of it."]
        app.ask("How do I export this?")
        try await eventually("it talks") { !spoken.isEmpty }
        isMuted.withLock { $0 = true }
        try await eventually("it writes") { !written.isEmpty }
        try await finish(app)
        XCTAssertTrue(app.lastReply.hasSuffix("Then you are done with all of it."))
        XCTAssertEqual(written.last, "Then you are done with all of it.")
        await app.shutdown()
    }

    /// The first step comes while the first sentence is still being read, and how the task ended stands there once.
    func testATaskWaitsForNoReader() async throws {
        let hands = NotedHands()
        let app = try app(isMuted: true, hands: hands)
        let mark = StepMark.ofThisLaunch.text
        StubAPI.answer = ["Sure, I am making a new message for you now.\n", "\(mark) key cmd+n\n", "\(mark) done \"It is there.\"\n"]
        app.ask("Make a new message")
        try await eventually("the step is done") { !hands.performed.isEmpty }
        XCTAssertEqual(written, ["Sure, I am making a new message for you now."])
        XCTAssertTrue(app.speaker.paper.isReading)
        try await finish(app)
        XCTAssertEqual(written, ["Sure, I am making a new message for you now.", "It is there."])
        XCTAssertEqual(spoken, [])
        XCTAssertTrue(app.speaker.paper.hasSaid(try XCTUnwrap(app.notice)), "or it would hang there twice")
        await app.shutdown()
    }

    // MARK: What it understood

    func testTheQuestionStandsThereUntilTheFirstWordAndTheVoiceIsNotWritten() async throws {
        let app = try app()
        (StubAPI.answer, StubAPI.pace) = (["", "", "From", " the API."], 0.35)
        try await talk(app)
        try await eventually("it shows what it understood") { app.speaker.paper.slip?.isQuestion == true }
        XCTAssertEqual(app.phase, .thinking)
        try await eventually("the answer begins") { app.speaker.paper.slip == nil }
        try await finish(app)
        XCTAssertEqual(asked.count, 1)
        XCTAssertEqual(written, [], "With the voice on there is no second text on the screen")
        XCTAssertEqual(app.lastQuestion, app.conversation.exchanges.last?.user)
        XCTAssertFalse(app.lastQuestion.isEmpty)
        app.clearHistory()
        XCTAssertEqual(app.lastQuestion, "")
        await app.shutdown()
    }

    func testATypedQuestionIsOnlyInThePanel() async throws {
        let app = try app()
        (StubAPI.answer, StubAPI.pace) = (["", "From the API."], 0.35)
        app.ask("Where is Save?")
        try await finish(app)
        XCTAssertEqual(slips, [])
        XCTAssertEqual(app.lastQuestion, "Where is Save?")
        await app.shutdown()
    }

    func testAFailureTakesTheQuestionAway() async throws {
        let app = try app()
        (StubAPI.answer, StubAPI.stop, StubAPI.pace) = ([""], nil, 0.6)
        try await talk(app)
        try await eventually("it stands there") { app.speaker.paper.slip != nil }
        try await eventually("it failed", within: 15) { if case .failed = app.phase { true } else { false } }
        XCTAssertNil(app.speaker.paper.slip)
        await app.shutdown()
    }

    // MARK: By voice

    func testWriteYourAnswersAndTalkToMeAgain() async throws {
        let app = try app()
        app.ask("Write your answers.")
        try await finish(app)
        XCTAssertFalse(Switch.speakAnswers.isOn(in: app.defaults))
        XCTAssertEqual(spoken, [])
        XCTAssertEqual(written.count, 1)
        app.ask("Talk to me again.")
        try await finish(app)
        XCTAssertTrue(Switch.speakAnswers.isOn(in: app.defaults))
        XCTAssertEqual(spoken.count, 1)
        XCTAssertEqual(written.count, 1)
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    /// Or somebody would wait for a voice that cannot be heard.
    func testTalkToMeAgainSaysWhenTheMacIsMuted() async throws {
        let app = try app(isMuted: true)
        app.ask("Talk to me again.")
        try await finish(app)
        XCTAssertEqual(spoken, [])
        XCTAssertTrue(try XCTUnwrap(written.first).contains("sound"))
        isMuted.withLock { $0 = false }
        app.ask("Talk to me again.")
        try await finish(app)
        XCTAssertEqual(spoken.count, 1)
        XCTAssertFalse(spoken[0].contains("sound"), "It looks anew")
        await app.shutdown()
    }

    // MARK: Esc

    func testOneEscSilencesWispAndWipesTheMarksButNoBoard() async throws {
        let app = try app()
        StubAPI.answer = [
            "@board flow \"Login\"\n@node a \"Sign in\" start\n@circle 800 450 100 50 \"Here\"\n",
            "It is the round one in the middle of the window. Click it once, then wait until the page is there again.",
        ]
        var talking: [Bool] = []
        app.drawings.$isTalking.removeDuplicates().sink { talking += [$0] }.store(in: &watching)
        app.ask("How do I sign in?")
        try await eventually("it talks") { app.drawings.isTalking && !spoken.isEmpty }
        XCTAssertTrue(app.drawings.screens.hasMarks)
        app.drawings.onSilence?()
        XCTAssertFalse(app.speaker.isSpeaking)
        XCTAssertFalse(app.drawings.screens.hasMarks)
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["Login"])
        XCTAssertEqual(app.phase, .idle)
        try await eventually("the key is given back") { !app.drawings.isTalking }
        XCTAssertFalse(app.lastReply.isEmpty, "What was said is still known")
        XCTAssertEqual(talking, [false, true, false], "The key is taken once and given back once")
        await app.shutdown()
    }

    /// The app in front needs its key: not for the 20 s of the marks, not while Wisp thinks or acts, and not while the panel is typed in.
    func testEscIsOnlyTakenWhileWispTalks() {
        func takes(_ isTalking: Bool, isPanelTyping: Bool = false, isActing: Bool = false) -> Bool {
            DrawingWindows.takesEscape(for: [], isPointerOnBoard: false, isPanelTyping: isPanelTyping, isActing: isActing, isTalking: isTalking)
        }
        XCTAssertTrue(takes(true))
        XCTAssertFalse(takes(false))
        XCTAssertFalse(takes(true, isPanelTyping: true))
        XCTAssertFalse(takes(true, isActing: true))
    }

    func testASecondEscRightAfterItClosesNoBoard() {
        let now = ContinuousClock.now
        let first = SilencingEsc().pressed(isTalking: true, at: now)
        XCTAssertEqual(first.act, .silence)
        let second = first.next.pressed(isTalking: false, at: now + .milliseconds(300))
        XCTAssertEqual(second.act, .nothing)
        XCTAssertEqual(second.next.pressed(isTalking: false, at: now + .milliseconds(600)).act, .closeSomething, "but the third does")
        XCTAssertEqual(first.next.pressed(isTalking: false, at: now + .seconds(2)).act, .closeSomething)
        XCTAssertEqual(SilencingEsc().pressed(isTalking: false, at: now).act, .closeSomething)
    }

    // MARK: What Wisp says by itself

    /// `notice` goes to the panel and beside the ember, where the same words stand already.
    func testWhatWispSaysByItselfStandsThereOnce() async throws {
        let app = try app(isMuted: true)
        app.ask("Hints first.")
        try await eventually("it stands there") { app.notice != nil }
        XCTAssertEqual(written.count, 1)
        XCTAssertTrue(app.speaker.paper.hasSaid(try XCTUnwrap(app.notice)))
        try await finish(app)
        await app.shutdown()
    }

    // MARK: A sample of the voice

    func testANewVoiceSaysOneLineOnceTheSliderRests() async throws {
        let app = try app()
        for _ in 0 ..< 5 {
            app.playSample()
            try await Task.sleep(for: .milliseconds(40))
        }
        try await eventually("it was said") { !spoken.isEmpty }
        try await finish(app)
        XCTAssertEqual(spoken, [AppState.sampleLine])
        XCTAssertEqual(app.lastReply, "", "It is no answer")
        app.defaults.set(false, forKey: Switch.speakAnswers.rawValue)
        app.playSample()
        try await eventually("also while answers are written: who picks a voice wants to hear it") { spoken.count == 2 }
        XCTAssertEqual(written, [])
        await app.shutdown()
    }

    func testAQuestionIsNeverInterruptedByASample() async throws {
        let app = try app()
        app.playSample()
        app.ask("Where is Save?")
        app.playSample()
        try await finish(app)
        XCTAssertEqual(spoken, ["From the API."])
        await app.shutdown()
    }

    func testAMutedMacSaysWhyThereIsNoSample() async throws {
        let app = try app(isMuted: true)
        app.playSample()
        try await eventually("it says so") { app.notice != nil }
        XCTAssertEqual(spoken, [])
        XCTAssertEqual(app.phase, .idle)
        await app.shutdown()
    }
}
