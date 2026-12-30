import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Whole questions to a model that is not Claude, on a made-up Mac.
@MainActor
final class OtherQuestionTests: CostTestCase {
    private static let counts = #"{"prompt_tokens":1000,"completion_tokens":20,"cost":0.002}"#

    private func app(
        _ replies: URLSession, model: String? = "a/seer", hands: NotedHands = NotedHands(), claude: URLSession = CountedAPI.session(.init())
    ) async throws -> AppState {
        let desk = OtherDesk(defaults: try settings(), keys: KeyRing(["https://openrouter.ai": "k"]).store, client: OtherClient(session: replies))
        desk.choose(.openRouter)
        if let model { desk.pick(model) }
        let app = try app(claude, via: .other, hands: hands, others: desk)
        await desk.settle()
        return app
    }

    func testAnAnswerIsSpokenDrawnAndCounted() async throws {
        let app = try await app(ChatAPI.talk(.says("```\n@board flow \"Tea\"\n@node a \"Boil\" start\n", "```\n", "Boil the water.", usage: Self.counts)))
        try await ask(app)
        XCTAssertEqual(heard.all, ["Boil the water."])
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["Tea"])
        let question = try XCTUnwrap(ChatAPI.questions.first)
        XCTAssertEqual(question.model, "a/seer")
        XCTAssertEqual(question.key, "Bearer k")
        XCTAssertTrue(String(decoding: question.body, as: UTF8.self).contains("data:image/jpeg;base64,"))
        XCTAssertFalse(String(decoding: question.body, as: UTF8.self).contains(HasteNote.minimalThinking.prefix(40)), "that is for Sonnet")
        XCTAssertEqual(app.ownRecord.cost?.words(in: Locale(identifier: "en_US")), "1 look, 1,000 tokens, 0.002 credits")
        XCTAssertEqual(CountedAPI.asked, [], "nothing goes to Anthropic")
        await app.shutdown()
    }

    func testATaskWithAFollowUp() async throws {
        let hands = NotedHands()
        let app = try await app(ChatAPI.talk(.says(Self.steps("Sure.\n```\n@do click e1\n```\n")), .says(Self.steps("  @do done \"Sent it.\"\n"))), hands: hands)
        try await ask(app, "Click Send")
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertEqual(ChatAPI.questions.count, 2)
        XCTAssertTrue(ChatAPI.questions.last?.talk.contains { $0.contains("Sure.") } == true, "it hears what it wrote")
        await app.shutdown()
    }

    func testTheTalkGoesOn() async throws {
        let app = try await app(ChatAPI.talk(.says("Up here."), .says("Because.")))
        try await ask(app)
        try await ask(app, "Why?")
        XCTAssertEqual(ChatAPI.questions.last?.talk, ["Where is Save?", "Up here."])
        await app.shutdown()
    }

    func testAnotherCompanyHearsNothingOfTheTalk() async throws {
        let app = try await app(ChatAPI.talk(.says("Up here."), .says("Hi.")), claude: CountedAPI.session(.init(text: "From Claude.")))
        app.use(.apiKey)
        try await ask(app, "A secret question?")
        XCTAssertEqual(app.conversation.exchanges.count, 1)
        app.use(.other)
        XCTAssertEqual(app.conversation.exchanges.count, 1, "looking around forgets nothing")
        try await ask(app)
        XCTAssertEqual(ChatAPI.questions.last?.talk, [])
        app.use(.apiKey)
        try await ask(app, "Another one?")
        XCTAssertEqual(app.conversation.exchanges.map(\.user), ["Another one?"])
        await app.shutdown()
    }

    func testNothingMovesToAnotherConnectionByItself() async throws {
        for reply in [ChatAPI.Reply.fails(401), .fails(402), .fails(503, headers: ["Retry-After": "0"]), .fails(500, headers: ["Retry-After": "0"])] {
            let app = try await app(ChatAPI.talk(reply))
            let reason = try await fail(app)
            XCTAssertTrue(reason.contains("OpenRouter"), reason)
            XCTAssertEqual(app.connection.kind, .other)
            XCTAssertEqual(CountedAPI.asked, [])
            await app.shutdown()
        }
    }

    func testAModelWithoutEyesSaysSo() async throws {
        let app = try await app(ChatAPI.talk(.fails(404, #"{"error":{"message":"No endpoints found that support image input"}}"#)))
        let reason = try await fail(app)
        XCTAssertTrue(reason.contains("can't see pictures"), reason)
        await app.shutdown()
    }

    func testARefusalTakesBackWhatWasDrawn() async throws {
        let app = try await app(ChatAPI.talk(.says("@board flow \"Tea\"\n@node a \"Boil\" start\nWell.", end: "content_filter")))
        let reason = try await fail(app)
        XCTAssertTrue(reason.contains("The model declined"), reason)
        XCTAssertEqual(app.drawings.boards.count, 0)
        await app.shutdown()
    }

    func testStoppingAnAnswer() async throws {
        let app = try await app(ChatAPI.talk(ChatAPI.Reply(pieces: [ChatAPI.event("First this. Then ")] + Array(repeating: ChatAPI.event("more "), count: 400), pace: 0.02)))
        app.ask("Where is Save?")
        try await eventually("it began to talk") { app.phase == .speaking }
        app.cancel()
        try await eventually("the connection is closed") { ChatAPI.stopped == 1 }
        XCTAssertEqual(app.phase, .idle)
        await app.shutdown()
    }

    func testWithoutAModelNothingIsAsked() async throws {
        let app = try await app(ChatAPI.talk(.says("Hi.")), model: nil)
        XCTAssertFalse(app.canAsk)
        XCTAssertEqual(app.connection.missing, .other(OtherError(.noModel, provider: .openRouter)))
        let reason = try await fail(app)
        XCTAssertEqual(reason, "Choose a model in the Wisp panel first.")
        XCTAssertEqual(ChatAPI.questions, [])
        await app.shutdown()
    }

    func testAReportNamesTheProviderAndNotTheModel() async throws {
        let app = try await app(ChatAPI.talk(.says("Hi."), .fails(400, #"{"error":{"message":"private words"}}"#)), model: "my-private-model")
        try await ask(app)
        XCTAssertTrue(app.report().text.contains("Answered by a model through OpenRouter"), app.report().text)
        _ = try await fail(app)
        let text = app.report().text
        XCTAssertTrue(text.contains("error 400 from OpenRouter"), text)
        for word in ["my-private-model", "private words"] { XCTAssertFalse(text.contains(word), text) }
        await app.shutdown()
    }
}

/// Which connection is on.
@MainActor
final class OtherChoiceTests: XCTestCase {
    func testItIsNeverOnWithoutBeingChosen() {
        XCTAssertEqual(ConnectionState().kind, .plan)
        XCTAssertEqual(ConnectionState(key: .saved).kind, .apiKey)
        XCTAssertEqual(ConnectionState(choice: .other).kind, .other)
    }

    func testACopyForOthersHasItToo() {
        XCTAssertEqual(ConnectionState(offersPlan: false).kinds, [.apiKey, .other])
        XCTAssertEqual(ConnectionState(offersPlan: false, choice: .other).kind, .other)
        XCTAssertEqual(ConnectionState().kinds, [.plan, .apiKey, .other])
    }

    func testWhoGetsThePictures() {
        XCTAssertEqual(ConnectionState(choice: .plan).recipient, ConnectionState(choice: .apiKey).recipient)
        XCTAssertEqual(ConnectionState(choice: .other).recipient, "https://api.openai.com")
    }

    func testALongListIsSortedByMaker() {
        let many = (0 ..< 40).map { OtherModel(id: "\($0 % 2 == 0 ? "a" : "b")/\($0)") }
        XCTAssertEqual(OtherModelMenu.makers(of: many).map(\.name), ["a", "b"])
        XCTAssertTrue(OtherModelMenu.makers(of: Array(many.prefix(5))).isEmpty)
        XCTAssertTrue(OtherModelMenu.makers(of: many + [OtherModel(id: "plain")]).isEmpty)
    }
}
