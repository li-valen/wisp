import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// A guide beside everything else that came with it: telling again, talking into a task, the slip under the menu bar, clicks on boards.
@MainActor
final class GuideTogetherTests: GuideTestCase {
    private static let film = "A GIF is a small film without sound."
    private func count(of words: String) -> Int { heard.all.filter { $0 == words }.count }

    // MARK: Say that again

    func testSayThatAgainIsAboutTheStep() async throws {
        let app = try await atGIF()
        app.ask("Say that again")
        try await eventually("the step once more") { self.count(of: "And GIF.") == 2 && app.phase == .idle }
        XCTAssertEqual(count(of: "Open the File menu."), 1, "The first step is what the conversation has")
        try await shows("GIF", app)
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    func testAfterAnAnswerInBetweenItIsAboutThat() async throws {
        let app = try await atExport(Self.film)
        app.ask("What is a GIF anyway?")
        try await eventually("it was answered") { self.heard.all.last == Self.film && app.phase == .idle }
        app.ask("Say that again")
        try await eventually("once more") { self.count(of: Self.film) == 2 && app.phase == .idle }
        XCTAssertEqual(count(of: "Now Export To, further down."), 1)
        XCTAssertEqual(label(app), "Export To", "And its ring is where it was")
        app.ask("Show me again")
        try await eventually("nothing was shown but the step") { self.count(of: "Now Export To, further down.") == 2 }
        try await cutter.clicks(Layout.export)
        try await shows("GIF", app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        await app.shutdown()
    }

    /// What was said last counts, and not the first step, which is the last answer in the conversation.
    func testOnceItIsOverTheLastWordsOfTheGuideAreSaidAgain() async throws {
        let app = try await atGIF()
        app.guide.lieDown()
        app.ask("Say that again")
        try await eventually("once more") { self.count(of: "And GIF.") == 2 && app.phase == .idle }
        XCTAssertEqual(count(of: "Open the File menu."), 1)
        XCTAssertNil(app.drawings.guideMark, "Nobody would take that ring away")
        await app.shutdown()
    }

    // MARK: What Claude is told

    /// One says "the first step only", the other "one after the other, and all of them on a board".
    func testSeveralThingsAtOnceAreNoGuide() async throws {
        let app = try wisp()
        for words in ["How can I improve this slide?", "How do I use these buttons?", "What are the best ways to do this, how can I improve?"] {
            XCTAssertNotNil(ManyThings.note(for: words), words)
            XCTAssertNil(app.guideNote(for: words), words)
        }
        XCTAssertNotNil(app.guideNote(for: Self.howTo))
        await app.shutdown()
    }
}
