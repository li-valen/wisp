import WispCore
import XCTest
@testable import Wisp

/// The head start with a model that is not Claude.
@MainActor
final class OtherEarlyTests: EarlyTestCase {
    func testAnEarlyQuestionGoesToTheChosenModelAndIsTheRealOne() async throws {
        let ring = KeyRing(["https://openrouter.ai": "k"])
        let desk = OtherDesk(defaults: try settings(), keys: ring.store, client: OtherClient(session: ChatAPI.talk(.says("It is up here."))))
        desk.choose(.openRouter)
        desk.pick("a/seer")
        let app = try app(via: .other, others: desk)
        await desk.settle()
        try await hold(app) { XCTAssertEqual(ChatAPI.questions.count, 1, "asked while the keys are down") }
        XCTAssertEqual(ChatAPI.questions.count, 1)
        XCTAssertEqual(heard.all, ["It is up here."])
        XCTAssertEqual(StubAPI.questions, [], "nothing goes to Anthropic")
        await app.shutdown()
    }
}
