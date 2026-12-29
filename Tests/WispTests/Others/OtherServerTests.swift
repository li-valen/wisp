import WispCore
import XCTest
@testable import Wisp

/// Whole questions over a real connection to a server on this Mac. Off unless asked for, see Fixtures/mock-chat:
/// `WISP_CHAT_SERVER=http://localhost:8123 swift test --filter OtherServerTests`
@MainActor
final class OtherServerTests: CostTestCase {
    private func app() async throws -> AppState {
        guard let server = ProcessInfo.processInfo.environment["WISP_CHAT_SERVER"] else { throw XCTSkip("Set WISP_CHAT_SERVER") }
        let desk = OtherDesk(defaults: try settings(), keys: KeyRing().store)
        desk.choose(.own)
        try desk.use(address: server)
        await desk.settle()
        XCTAssertEqual(desk.state.list, .loaded([OtherModel(id: "blind"), OtherModel(id: "seer")]))
        desk.pick("seer")
        let app = try app(CountedAPI.session(.init()), via: .other, others: desk)
        await desk.settle()
        return app
    }

    func testAnAnswerWithABoard() async throws {
        let app = try await app()
        try await ask(app, "How do I make tea?")
        XCTAssertEqual(app.drawings.boards.map(\.board.title), ["Tea"])
        XCTAssertEqual(heard.all, ["Boil the water, then pour it."])
        XCTAssertEqual(app.ownRecord.cost?.tokens, TokenCount(fresh: 1200, written: 40, isWhole: true))
        await app.shutdown()
    }

    func testWhatGoesWrong() async throws {
        let app = try await app()
        app.useOther(model: "blind")
        let blind = try await fail(app)
        XCTAssertTrue(blind.contains("can't see pictures"), blind)
        app.useOther(model: "nobody")
        app.dismissFailure()
        let unknown = try await fail(app)
        XCTAssertTrue(unknown.contains("does not have this model"), unknown)
        XCTAssertTrue(app.useOther(address: "http://localhost:9"))
        app.useOther(model: "seer")
        app.dismissFailure()
        let gone = try await fail(app)
        XCTAssertTrue(gone.contains("Nothing answers at this address on your Mac"), gone)
        await app.shutdown()
    }
}
