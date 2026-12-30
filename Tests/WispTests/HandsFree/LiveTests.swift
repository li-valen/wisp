import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Without a key things are done while they are still being said.
@MainActor
final class LiveTests: HandsFreeTestCase {
    /// Words with a time for each, so that a test knows what was said by then.
    private static func slowly(_ words: String, every milliseconds: Int = 450) -> SpokenScript {
        var script = SpokenScript()
        script.timedWords = words.split(separator: " ").enumerated().map { .init(String($0.element), 300 + milliseconds * $0.offset ... 300 + milliseconds * ($0.offset + 1) - 50) }
        script.finalText = words
        return script
    }

    private var scrolls: Int { hands.performed.count { $0.hasPrefix("scroll") } }

    func testCommandsAreDoneWhileTheyTalkOn() async throws {
        let app = try await listening([Self.slowly("scroll down and scroll up and scroll down and scroll up")])
        try await eventually("the first one is done", within: 5) { self.scrolls >= 1 }
        XCTAssertTrue(app.isHeld, "They still talk")
        try await eventually("and all four in the end", within: 10) { self.scrolls == 4 && !app.isHeld && app.phase == .idle }
        try await Task.sleep(for: .milliseconds(1_200))
        XCTAssertEqual(scrolls, 4, "None twice")
        XCTAssertEqual(StubAPI.questions.count, 0, app.lastQuestion)
        XCTAssertTrue(app.isHandsFree)
        app.endHandsFree()
        await app.shutdown()
    }

    func testTheRestGoesToClaudeWithoutWhatWasDone() async throws {
        answer("Eight.")
        let app = try await listening([Self.slowly("scroll down and tell me how many planets there are", every: 300)])
        try await eventually("it was answered", within: 12) { app.lastReply == "Eight." }
        XCTAssertEqual(scrolls, 1)
        XCTAssertEqual(app.lastQuestion, "tell me how many planets there are")
        app.endHandsFree()
        await app.shutdown()
    }

    func testAKeyWaitsForTheEndOfTheSentence() async throws {
        let app = try await listening([Self.slowly("undo and scroll down and where is it", every: 300)])
        try await eventually("words are there") { app.handsFree.turn.text.contains("where") }
        XCTAssertEqual(hands.performed.count, 0)
        app.endHandsFree()
        await app.shutdown()
    }

    /// The hands of a task do not begin while the sentence may still become another one.
    func testTheHandsWaitUntilTheSentenceIsCertain() async throws {
        let app = try await listening([])
        app.handsFree.certainAt = .now + .milliseconds(400)
        app.followsDoubt(at: .now)
        XCTAssertTrue(app.hands.isResting)
        try await eventually("then they go on", within: 1) { !app.hands.isResting }
        XCTAssertNil(app.handsFree.certainAt)
        app.endHandsFree()
        await app.shutdown()
    }
}
