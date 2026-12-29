import HeadStartCore
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// "How far is Bergen": the map opens while they are still holding the keys, and Claude hears of it with the question.
@MainActor
final class ReadyQuestionTests: EarlyTestCase {
    private static let map = "https://www.google.com/maps/dir/?api=1&destination=Bergen"

    func testThePageOpensBeforeTheKeysAreUp() async throws {
        let app = try app("how far is Bergen from here")
        answer("From where you are now, let me see.\n@do open \"\(Self.map)\"\n", "Eight hours.")
        try await hold(app) {
            XCTAssertEqual(hands.openedAhead, [Self.map])
            XCTAssertEqual(hands.performed, [], "Nothing else was done")
            XCTAssertEqual(heard.all, [])
        }
        XCTAssertEqual(app.headStart.record.right, 1, "The early question says the same as the real one")
        XCTAssertTrue(try sent(0).prompt.contains("open that very address"))
        XCTAssertTrue(try sent(0).prompt.contains(Self.map))
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertEqual(heard.all.joined(separator: " "), "From where you are now, let me see. Eight hours.")
        await app.shutdown()
    }

    func testWithoutAHeadStartItOpensWithTheLastWord() async throws {
        let app = try app("how far is Bergen from here", isOn: false)
        answer("Eight hours.")
        try await hold(app) { XCTAssertEqual(hands.openedAhead, []) }
        XCTAssertEqual(hands.openedAhead, [Self.map])
        XCTAssertEqual(heard.all, ["Eight hours."], "If Claude does not want it, nobody hears of it")
        await app.shutdown()
    }

    func testATypedQuestionOpensItToo() async throws {
        let app = try app()
        app.ask("How far is Bergen from here?")
        try await finish(app)
        XCTAssertEqual(hands.openedAhead, [Self.map])
        await app.shutdown()
    }

    func testAllOtherQuestionsOpenNothing() async throws {
        let app = try app("how far is the deadline from now")
        try await hold(app)
        XCTAssertEqual(hands.openedAhead, [])
        XCTAssertFalse(try sent(0).prompt.contains("getting this page ready"))
        await app.shutdown()
    }

    func testWithoutThePermissionNothingOpens() async throws {
        isAccessibilityAllowed = false
        let app = try app("how far is Bergen from here")
        try await hold(app)
        XCTAssertEqual(hands.openedAhead, [])
        await app.shutdown()
    }

    func testAnotherMapIsASetting() async throws {
        try settings().set("https://maps.example/?to={}", forKey: "way.route")
        let app = try app("how far is Bergen from here")
        try await hold(app)
        XCTAssertEqual(hands.openedAhead.first, "https://maps.example/?to=Bergen")
        await app.shutdown()
    }
}
