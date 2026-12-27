import WispCore
import XCTest
@testable import Wisp

/// Whole conversations in which something is explained and then handed over, with every sense and Claude replaced. No window is
/// opened. What the engine then does with the note is tested in its own package.
@MainActor
final class HandoverQuestionTests: PlanTestCase {
    private static let howTo = "How do I export this?"
    private static let twoSteps = [
        "@step 1 640 312 \"Share\"\nClick Share up ", "here.\n@step 2 655 488 \"Export\"\nThen pick Export.",
    ]
    private static let spoken = "Click Share up here. Then pick Export."

    private var now = ContinuousClock.now

    override func setUp() async throws { StubAPI.reset() }

    override func tearDown() async throws {
        StubAPI.reset()
        try await super.tearDown()
    }

    private func app(hearing script: SpokenScript = SpokenScript(), canAct: Bool = true) throws -> AppState {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        let app = AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: ScriptedEars(script)),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(
                find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { CGPoint(x: 700, y: 500) }
            ),
            drawings: Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
        ), defaults: defaults)
        app.drawings.handover.canAct = { canAct }
        app.drawings.handover.now = { [unowned self] in now }
        app.drawings.handover.frontApp = { "Preview" }
        return app
    }

    private func ask(_ app: AppState, _ question: String, answering pieces: [String] = ["Fine."]) async throws {
        StubAPI.answer = pieces
        try await answered(app) { app.ask(question) }
    }

    /// Does something that asks one question, and waits until the voice is done.
    private func answered(_ app: AppState, by work: () -> Void) async throws {
        let before = StubAPI.questions.count
        work()
        try await eventually("it was answered", within: 15) {
            if case let .failed(reason) = app.phase { XCTFail(reason); return true }
            return app.phase == .idle && StubAPI.questions.count > before
        }
        XCTAssertEqual(StubAPI.questions.count, before + 1)
    }

    /// The texts of the newest request, the question last, and how many pictures came with it.
    private func request() throws -> (texts: [String], images: Int) {
        let stream = try XCTUnwrap(StubAPI.questions.last?.httpBodyStream)
        stream.open()
        defer { stream.close() }
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: stream) as? [String: Any])
        let blocks = try XCTUnwrap(body["messages"] as? [[String: Any]]).flatMap { message -> [[String: Any]] in
            message["content"] as? [[String: Any]] ?? [["type": "text", "text": message["content"] as? String ?? ""]]
        }
        return (blocks.compactMap { $0["text"] as? String }, blocks.filter { $0["type"] as? String == "image" }.count)
    }

    // MARK: Handing over

    func testDoItForMeSendsNewPicturesAndWhatWasShown() async throws {
        let app = try app()
        try await ask(app, Self.howTo, answering: Self.twoSteps)
        XCTAssertNotNil(app.drawings.handover.slip)
        try await ask(app, "Do it for me", answering: ["It is on your desktop."])
        let sent = try request()
        XCTAssertEqual(sent.images, 2)
        let last = try XCTUnwrap(sent.texts.last)
        let places = try [Self.howTo, Self.spoken, "\"Share\"", "\"Export\""].map { try XCTUnwrap(last.range(of: $0), last).lowerBound }
        XCTAssertEqual(places, places.sorted())
        XCTAssertTrue(last.hasSuffix("\n\nDo it for me"), last)
        for place in ["640", "312", "655", "488"] { XCTAssertFalse(sent.texts.contains { $0.contains(place) }, place) }
        await app.shutdown()
    }

    func testTheNextStepIsOnlyOneStep() async throws {
        let app = try app()
        try await ask(app, Self.howTo, answering: Self.twoSteps)
        try await ask(app, "Okay, do the next step")
        let last = try XCTUnwrap(try request().texts.last)
        XCTAssertTrue(last.contains("Do only the next step"), last)
        XCTAssertTrue(last.hasSuffix("\n\nOkay, do the next step"), last)
        await app.shutdown()
    }

    func testTheSlipAsksTheSame() async throws {
        let app = try app()
        try await ask(app, Self.howTo, answering: Self.twoSteps)
        StubAPI.answer = ["It is on your desktop."]
        try await answered(app) { app.drawings.handover.accept() }
        XCTAssertNil(app.drawings.handover.slip)
        XCTAssertEqual(app.drawings.screens.map(\.marks.count), [0, 0], "The old marks go at once")
        let last = try XCTUnwrap(try request().texts.last)
        XCTAssertTrue(last.contains(Self.howTo) && last.hasSuffix("\n\nDo it for me"), last)
        await app.shutdown()
    }

    func testItCanBeSaid() async throws {
        let words = ["Do", "it", "for", "me"].enumerated().map { SpokenScript.Word($1, $0 * 90...$0 * 90 + 80) }
        let app = try app(hearing: SpokenScript(timedWords: words))
        try await ask(app, Self.howTo, answering: Self.twoSteps)
        XCTAssertNotNil(app.drawings.handover.slip)
        StubAPI.answer = ["It is on your desktop."]
        app.beginListening()
        XCTAssertNil(app.drawings.handover.slip, "It goes when the keys go down")
        try await Task.sleep(for: .milliseconds(700))
        try await answered(app) { app.finishListening() }
        let last = try XCTUnwrap(try request().texts.last)
        // The recognizer of the script ends every sentence like this.
        XCTAssertTrue(last.contains(Self.spoken) && last.hasSuffix("\n\nDo it for me?"), last)
        await app.shutdown()
    }

    func testAnAnswerThatIsStillBeingSpokenCanBeHandedOver() async throws {
        let app = try app()
        (StubAPI.answer, StubAPI.pace) = (Self.twoSteps + [" ", "And then", " wait", " for", " a", " while."], 0.1)
        app.ask(Self.howTo)
        try await eventually("it showed both") { app.drawings.screens.first?.marks.count == 2 && app.phase == .speaking }
        StubAPI.pace = 0
        try await ask(app, "You do it")
        let last = try XCTUnwrap(try request().texts.last)
        XCTAssertTrue(last.contains("Click Share up here."), last)
        XCTAssertTrue(last.contains("1. \"Share\""), last)
        await app.shutdown()
    }

    func testTheConversationKeepsTheWordsAndTheResultAndNotTheNote() async throws {
        let app = try app()
        try await ask(app, Self.howTo, answering: Self.twoSteps)
        try await ask(app, "Do it for me", answering: ["It is on your desktop."])
        XCTAssertEqual(app.lastReply, "It is on your desktop.")
        try await ask(app, "Thanks")
        let texts = try request().texts
        XCTAssertTrue(texts.contains("Do it for me"), "\(texts)")
        XCTAssertTrue(texts.contains("It is on your desktop."))
        XCTAssertFalse(texts.contains { $0.contains("A note from Wisp") }, "\(texts)")
        await app.shutdown()
    }

    /// "Do it for me" alone in an empty place does not say what, so the companion keeps its label there until the slip goes.
    func testTheCompanionStaysAtThePointAsLongAsTheSlip() async throws {
        let app = try app()
        try await ask(app, "Where is Share?", answering: ["@point 640 312 \"Share\"\nUp here."])
        XCTAssertNotNil(app.drawings.handover.slip)
        var hasLeft = false
        let staying = Task { try await app.stayAtThePoint(); hasLeft = true }
        try await Task.sleep(for: AppState.Timing.pointLinger + .milliseconds(500))
        XCTAssertFalse(hasLeft)
        app.drawings.handover.clickedElsewhere()
        try await staying.value

        let asked = Task { try await app.stayAtThePoint() }
        asked.cancel()
        do {
            try await asked.value
            XCTFail("A new question sends the companion home by itself")
        } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        await app.shutdown()
    }

    func testWithoutASlipTheCompanionLeavesAsBefore() async throws {
        let app = try app(canAct: false)
        try await ask(app, "Where is Share?", answering: ["@point 640 312 \"Share\"\nUp here."])
        let time = try await ContinuousClock().measure { try await app.stayAtThePoint() }
        XCTAssertLessThan(time, AppState.Timing.pointLinger + .milliseconds(500))
        await app.shutdown()
    }

    /// They click Share while the voice is still busy with it.
    func testAClickDuringTheVoiceMeansNoSlip() async throws {
        let app = try app()
        (StubAPI.answer, StubAPI.pace) = (Self.twoSteps + [" ", "And then", " wait", " for", " a", " while."], 0.1)
        app.ask(Self.howTo)
        try await eventually("it showed both") { app.drawings.screens.first?.marks.count == 2 && app.phase == .speaking }
        app.drawings.handover.clickedElsewhere()
        try await eventually("the voice ended", within: 15) { app.phase == .idle }
        XCTAssertNil(app.drawings.handover.slip)
        XCTAssertEqual(app.drawings.screens.first?.marks.count, 2, "What was shown stays")
        try await ask(app, "Do it for me")
        XCTAssertTrue(try XCTUnwrap(try request().texts.last).contains(Self.howTo), "The words still work")
        await app.shutdown()
    }

    // MARK: Not handing over

    func testWithoutSomethingShownItIsAPlainQuestion() async throws {
        let app = try app()
        func isPlain(_ why: String) async throws {
            try await ask(app, "Do it for me")
            XCTAssertEqual(try request().texts.last, "Do it for me", why)
        }
        try await isPlain("Nothing was asked yet")
        try await ask(app, Self.howTo, answering: ["Open the File menu."])
        try await isPlain("Nothing was marked")
        try await ask(app, Self.howTo, answering: Self.twoSteps)
        now += .seconds(180)
        try await isPlain("Three minutes have passed")
        try await ask(app, Self.howTo, answering: Self.twoSteps)
        try await ask(app, "Who won the match yesterday?")
        try await isPlain("Another question came between")
        try await ask(app, Self.howTo, answering: Self.twoSteps)
        app.clearHistory()
        XCTAssertNil(app.drawings.handover.slip)
        try await isPlain("It was forgotten")
        try await ask(app, Self.howTo, answering: Self.twoSteps)
        app.macWasLocked()
        XCTAssertNil(app.drawings.handover.slip)
        try await isPlain("The Mac was locked")
        await app.shutdown()
    }

    func testTheWordsInAnAnswerStartNothing() async throws {
        let app = try app()
        try await ask(app, "What does this page say?", answering: ["@circle 640 312 90 40 \"Do it for me\"\n", "Do it for me. Do the next step."])
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertNil(app.drawings.handover.slip)
        XCTAssertEqual(app.phase, .idle)
        await app.shutdown()
    }

    func testWithoutTheEngineThereIsNoSlipButTheWordsStillCarryWhatWasShown() async throws {
        let app = try app(canAct: false)
        try await ask(app, Self.howTo, answering: Self.twoSteps)
        XCTAssertNil(app.drawings.handover.slip)
        try await ask(app, "Do it for me")
        XCTAssertTrue(try XCTUnwrap(try request().texts.last).contains(Self.spoken))
        await app.shutdown()
    }
}
