import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Which text "copy that" means, and how much of it there is.
@MainActor
final class CopyThatTests: DiaryTestCase {
    private static let list = "@board text \"Packing list\"\n@text \"- Tent\"\nFor the trip."
    private static let reply = "@board text \"To Anna\"\n@text \"Friday works.\"\nIt says yes."

    private func say(_ words: String, _ app: AppState) -> OwnAnswer? { app.ownAnswer(to: Sentence(text: words)) }

    private func appWithBoth(closing: Bool = true) async throws -> AppState {
        let app = try await app(keeps: true)
        script(Self.list, Self.reply, "It is Friday.")
        try await ask(app, "Write me a packing list")
        if closing { app.drawings.close(app.drawings.boards[0].id) }
        try await ask(app, "Write me a reply to this")
        return app
    }

    // MARK: - What was brought back

    func testWhatWasBroughtBackIsCopied() async throws {
        let app = try await appWithBoth()
        XCTAssertEqual(say("Copy that", app), .says("Copied."))
        XCTAssertEqual(say("Bring back the packing list", app), .done)
        for sentence in ["Copy that", "Copy the list", "Copy that board"] { XCTAssertEqual(say(sentence, app), .says("Copied."), sentence) }
        XCTAssertEqual(copied, ["Friday works.", "- Tent", "- Tent", "- Tent"])
        app.drawings.close(try XCTUnwrap(app.drawings.boards.last).id)
        XCTAssertEqual(say("Copy that", app), .says("Copied."))
        XCTAssertEqual(copied.last, "Friday works.", "the other one is closed again")
        await app.shutdown()
    }

    /// It was open all the time, and Wisp only pointed at it.
    func testWhatWasPointedOutIsCopied() async throws {
        let app = try await appWithBoth(closing: false)
        XCTAssertEqual(say("Bring back the packing list", app), .done)
        for sentence in ["Copy that", "Copy the board"] { XCTAssertEqual(say(sentence, app), .says("Copied."), sentence) }
        XCTAssertEqual(copied, ["- Tent", "- Tent"])
        await app.shutdown()
    }

    func testTheNextAnswerCountsAgain() async throws {
        let app = try await appWithBoth()
        XCTAssertEqual(say("Bring back the packing list", app), .done)
        try await ask(app, "What day is it?")
        XCTAssertNil(say("Copy that", app), "the last answer wrote nothing")
        XCTAssertEqual(copied, [])
        await app.shutdown()
    }

    /// A diagram was brought back, and "that" does not reach behind it.
    func testAnOlderTextIsNotMeantAfterADiagram() async throws {
        let app = try await app(keeps: true)
        script("@board flow \"Login\"\n@node a \"Sign in\" start\nLike this.", Self.reply)
        try await ask(app, "How does the login work?")
        app.drawings.close(app.drawings.boards[0].id)
        try await ask(app, "Write me a reply to this")
        XCTAssertEqual(say("Bring back the login board", app), .done)
        XCTAssertNil(say("Copy that", app))
        XCTAssertEqual(copied, [])
        await app.shutdown()
    }

    // MARK: - A text that was cut off

    func testATextThatWasCutOffIsNotCalledWhole() async throws {
        let app = try await app(keeps: true)
        (StubAPI.answer, StubAPI.pace) = (["@board text \"Trip\"\n"] + (1 ... 40).map { "@text \"- Thing \($0)\"\n" } + ["Forty things."], 0.05)
        app.ask("Write me a packing list")
        try await eventually("it writes") { (app.drawings.boards.first?.page?.lines.count ?? 0) > 5 }
        app.cancel()
        XCTAssertEqual(say("Copy that", app), .says("Copied what is there. The rest did not come."))
        XCTAssertLessThan(try XCTUnwrap(copied.last).components(separatedBy: "\n").count, 40)
        (StubAPI.answer, StubAPI.pace) = (["@text 40 \"- Thing 40\"\nThat was the last one."], 0)
        try await ask(app, "Go on")
        XCTAssertEqual(say("Copy that", app), .says("Copied."), "the rest came")
        await app.shutdown()
    }
}

/// "This" with a ring around a part of a board.
@MainActor
final class CopyCircledTests: TraceTestCase {
    private static let steps = """
    @board text "Steps"
    @text "1. Open System Settings and look for Privacy."
    @text "2. Turn on FileVault with the switch there."
    @text "3. Write down the key that it shows."
    """

    private func copy(_ words: String, around ids: [String], of lines: String) async throws -> (AppState, String?) {
        var heard = EarlyTestCase.script(words)
        heard.finalText = words
        let measured = try Self.draw(lines)
        let box = try ids.map(measured.area).reduce(CGRect.null) { $0.union($1) }
        let pointer = ScriptedPointer([.around(ids.isEmpty ? measured.ring(1.45) : box.insetBy(dx: -box.width * 0.12, dy: -box.height * 0.2))])
        let app = try app(pointer, hearing: heard)
        try Self.draw(lines, on: app.drawings)
        try await sayAloud(app, pointer)
        try await eventually("it was copied") { app.notice != nil }
        return (app, app.notice)
    }

    func testOnlyTheCircledLineIsCopied() async throws {
        let (app, notice) = try await copy("Copy this", around: ["2"], of: Self.steps)
        XCTAssertEqual(copied, "2. Turn on FileVault with the switch there.")
        XCTAssertEqual(notice, "Copied that part.")
        await app.shutdown()
    }

    func testARingAroundAllOfItCopiesAllOfIt() async throws {
        let (app, notice) = try await copy("Copy this", around: [], of: Self.steps)
        XCTAssertEqual(copied?.components(separatedBy: "\n").count, 3)
        XCTAssertEqual(notice, "Copied.")
        await app.shutdown()
    }

    /// A picture cannot be cut like that, so they hear what they got.
    func testAPartOfAPictureIsCopiedWithTheRest() async throws {
        let (app, notice) = try await copy("Copy this", around: ["a"], of: "@board flow \"Login\"\n@node a \"Sign in\" start\n@node b \"Check\"\n@edge a b")
        XCTAssertEqual(notice, "Copied the whole board.")
        await app.shutdown()
    }
}
