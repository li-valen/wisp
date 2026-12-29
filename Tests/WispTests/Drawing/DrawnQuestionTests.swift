import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Whole questions with two displays, answered by a scripted stream that talks and draws. No window is opened.
@MainActor
final class DrawnQuestionTests: PlanTestCase {
    private final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var sentences: [String] = []
        var all: [String] { lock.withLock { sentences } }
        func add(_ sentence: String) { lock.withLock { sentences += [sentence] } }
    }

    private static let answer = """
    @circle 800 450 100 50 "Share button" s2
    @point 800 450 "Share" s2
    It is on your other screen. @board flow "Sharing a page"
    @node a "Click Share" start
    First you click it, then you pick a person.
    @node b "Pick someone" result
    @edge a b "then"
    That is all.
    """
    private static let words = ["It is on your other screen.", "First you click it, then you pick a person.", "That is all."]

    private let heard = Heard()
    private var places: [CGPoint] = []
    private var milestones: [Milestone] = []

    override func setUp() async throws {
        StubAPI.reset()
        SilentSynthesizer.onSpeak = { [heard] in heard.add($0) }
    }

    override func tearDown() async throws {
        SilentSynthesizer.onSpeak = nil
        StubAPI.reset()
        try await super.tearDown()
    }

    private func settings() throws -> UserDefaults {
        try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
    }

    private func app() throws -> AppState {
        let defaults = try settings()
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { "sk-ant-test" }, save: { _ in }, delete: {}),
            client: ClaudeClient(session: StubAPI.session()), defaults: defaults
        )
        try connector.loadKey()
        let app = AppState(connector: connector, senses: Senses(
            permissions: Permissions(defaults: defaults, reader: .allGranted), dictation: Dictation(ears: ScriptedEars()),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(
                find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { CGPoint(x: 700, y: 500) }
            ),
            drawings: Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
        ), defaults: defaults)
        app.onPoint = { [weak self] in self?.places += [$0] }
        app.onMilestone = { [weak self] in self?.milestones += [$0] }
        return app
    }

    private func pieces(_ text: String, of length: Int) -> [String] {
        stride(from: 0, to: text.count, by: length).map { String(text.dropFirst($0).prefix(length)) }
    }

    private func ask(_ app: AppState, _ question: String) async throws {
        let before = StubAPI.questions.count
        app.ask(question)
        try await eventually("it was answered", within: 15) {
            if case let .failed(reason) = app.phase { XCTFail(reason); return true }
            return app.phase == .idle && StubAPI.questions.count > before
        }
    }

    /// The JSON of the newest question.
    private func request() throws -> (system: String, texts: [String], images: Int) {
        let stream = try XCTUnwrap(StubAPI.questions.last?.httpBodyStream)
        stream.open()
        defer { stream.close() }
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: stream) as? [String: Any])
        let blocks = try XCTUnwrap(body["messages"] as? [[String: Any]]).flatMap { message -> [[String: Any]] in
            message["content"] as? [[String: Any]] ?? [["type": "text", "text": message["content"] as? String ?? ""]]
        }
        let system = body["system"] as? String ?? (body["system"] as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined()
        return (system ?? "", blocks.compactMap { $0["text"] as? String }, blocks.filter { $0["type"] as? String == "image" }.count)
    }

    // MARK: One stream

    func testAStreamCutAnywhereIsSpokenAndDrawnTheSame() async throws {
        for length in [1, 4, 11, 1000] {
            (places, milestones) = ([], [])
            StubAPI.answer = pieces(Self.answer, of: length)
            let app = try app()
            let before = heard.all.count
            try await ask(app, "How do I share this?")
            XCTAssertEqual(Array(heard.all.dropFirst(before)), Self.words, "pieces of \(length)")
            XCTAssertEqual(app.lastReply, Self.words.joined(separator: " "))

            // Half across and half down the picture of the monitor, once for the mark and once for the companion.
            let monitor = TwoDisplays.monitor.frame
            XCTAssertEqual(places.count, 2)
            XCTAssertEqual(places[1].x, monitor.midX, accuracy: 1)
            XCTAssertEqual(places[1].y, monitor.midY, accuracy: 1)
            XCTAssertEqual(app.drawings.screens.map(\.marks.count), [0, 1])
            let board = try XCTUnwrap(app.drawings.boards.first)
            XCTAssertEqual(board.board.ink.nodes.map(\.text), ["Click Share", "Pick someone"])
            XCTAssertTrue(TwoDisplays.laptop.frame.contains(board.frame), "Where the pointer is")
            XCTAssertEqual(milestones.count, Set(milestones).count, "Every step is reached once")
            await app.shutdown()
        }
    }

    func testNeitherHistoryNorPicturesHoldDrawings() async throws {
        let app = try app()
        StubAPI.answer = pieces(Self.answer, of: 5)
        try await ask(app, "How do I share this?")
        StubAPI.answer = ["They did."]
        try await ask(app, "Who won the match yesterday?")
        let sent = try request()
        XCTAssertEqual(sent.images, 2, "Only the new pictures")
        XCTAssertFalse(sent.texts.dropLast().contains { $0.contains("@") || $0.contains("Pick someone") }, "\(sent.texts)")
        let last = try XCTUnwrap(sent.texts.last)
        XCTAssertTrue(last.hasPrefix("The board that is open now"), "Claude decides whether it still belongs to the subject")
        XCTAssertTrue(last.hasSuffix("\n\nWho won the match yesterday?"), last)
        await app.shutdown()
    }

    func testAnOpenBoardCanBeChangedByTheNextQuestion() async throws {
        let app = try app()
        StubAPI.answer = pieces(Self.answer, of: 9)
        try await ask(app, "How do I share this?")
        let id = app.drawings.boards.first?.id
        StubAPI.answer = ["@node c \"Send it\" result\n@ed", "ge b c\nThen you send it."]
        try await ask(app, "Add a step after this")
        let sent = try request()
        let last = try XCTUnwrap(sent.texts.last)
        XCTAssertTrue(last.contains("@node b \"Pick someone\" result"), last)
        XCTAssertTrue(last.hasSuffix("\n\nAdd a step after this"), last)
        XCTAssertEqual(app.drawings.boards.map(\.id), [id])
        XCTAssertEqual(app.drawings.boards.first?.board.ink.edges.count, 2)
        app.clearHistory()
        XCTAssertEqual(app.drawings.boards, [], "Forgetting forgets the board, too")
        await app.shutdown()
    }

    func testAnInterruptedAnswerStopsDrawingAndKeepsOnlyWords() async throws {
        let app = try app()
        StubAPI.answer = pieces(Self.answer + "\n@node z \"Too late\"\nToo late.", of: 6)
        StubAPI.pace = 0.03
        app.ask("How do I share this?")
        try await eventually("the board opened") { !app.drawings.boards.isEmpty }
        app.beginListening()
        try await eventually("it listens") { app.phase == .listening }
        XCTAssertEqual(app.drawings.screens.map(\.marks.count), [0, 1], "The person may be about to keep it")
        try await eventually("the words are a question") { !app.lastReply.isEmpty }
        let (board, reply) = (app.drawings.boards, app.lastReply)
        XCTAssertEqual(app.drawings.screens.map(\.marks.count), [0, 1], "Nor now, as long as not all words are known")
        XCTAssertEqual(board.count, 1, "The new question may be about the board")
        XCTAssertTrue(reply.hasPrefix(Self.words[0]), reply)
        XCTAssertFalse(reply.contains("@") || reply.contains("Click Share"), reply)
        try await Task.sleep(for: .milliseconds(600))
        // What was seen in part is there as a whole.
        XCTAssertEqual(app.drawings.boards.map(\.board), board.map(\.board), "Nothing of the old answer is drawn any more")
        XCTAssertFalse(app.drawings.boards.contains { $0.seen != nil })
        app.cancel()
        await app.shutdown()
    }

    func testAnAnswerThatOnlyDrawsStillSaysSomething() async throws {
        let app = try app()
        StubAPI.answer = ["@circle 10 20 30 40 \"Save\"", "\n"]
        try await ask(app, "Where is Save?")
        XCTAssertEqual(heard.all, [Drawings.wordsForSilence])
        XCTAssertEqual(app.lastReply, Drawings.wordsForSilence)
        await app.shutdown()
    }

    func testTheOldTagStillWorksWhenNothingElsePoints() async throws {
        let app = try app()
        StubAPI.answer = ["It is up here. [POI", "NT:800,450:Save:screen2]"]
        try await ask(app, "Where is Save?")
        XCTAssertEqual(places.map(\.x), [TwoDisplays.monitor.frame.midX])
        places = []
        StubAPI.answer = ["@point 0 0 \"New\"\nIt is up here. [POINT:800,450:Save:screen2]"]
        try await ask(app, "Where is New?")
        XCTAssertEqual(places, [CGPoint(x: 0, y: TwoDisplays.laptop.frame.maxY.nextDown)], "Only the draw line counts")
        XCTAssertEqual(heard.all, ["It is up here.", "It is up here."])
        await app.shutdown()
    }

    func testTurningDrawingOffChangesTheQuestionAndTheAnswer() async throws {
        let app = try app()
        StubAPI.answer = pieces(Self.answer, of: 8)
        try settings().set(false, forKey: "drawings")
        try await ask(app, "How do I share this?")
        XCTAssertFalse(try request().system.contains("@board"))
        XCTAssertEqual(heard.all, Self.words)
        XCTAssertEqual(app.drawings.boards, [])
        XCTAssertEqual(places.count, 1, "The companion still points")
        try settings().removeObject(forKey: "drawings")
        try await ask(app, "How do I share this?")
        XCTAssertTrue(try request().system.contains("@board"), "It is on unless it was turned off")
        await app.shutdown()
    }

    // MARK: Double press

    func testTwoQuickTapsOpenThePanelAndAskNothing() async throws {
        let app = try app()
        var (opened, holds) = (0, 0)
        app.onDoublePress = { opened += 1 }
        app.onHold = { holds += 1 }
        for (gap, expected) in [(60, 1), (700, 1), (60, 2)] {
            app.beginListening()
            try await Task.sleep(for: .milliseconds(50))
            app.finishListening()
            if gap == 60, opened < expected {
                try await Task.sleep(for: .milliseconds(gap))
                app.beginListening()
                try await Task.sleep(for: .milliseconds(50))
                app.finishListening()
            } else {
                try await Task.sleep(for: .milliseconds(gap))
            }
            // The panel waits a moment for a third tap, and the next one after that is another matter.
            try await Task.sleep(for: .milliseconds(500))
            XCTAssertEqual(opened, expected, "gap \(gap)")
        }
        XCTAssertEqual(app.phase, .idle)
        XCTAssertEqual(StubAPI.questions.count, 0)
        XCTAssertEqual(holds, 0, "so the panel stays open, and what is being typed in it stays there")
        app.beginListening()
        try await eventually("the keys were held") { holds > 0 }
        XCTAssertEqual(app.phase, .listening)
        app.cancel()
        await app.shutdown()
    }
}
