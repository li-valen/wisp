import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Whole questions for which Wisp types something, and what the file has of that.
@MainActor
final class DiaryTypedTests: DiaryTestCase {
    /// A field to type in instead of the button "Send".
    private final class FieldHands: NotedHands, @unchecked Sendable {
        private let name: String, kind: ElementKind
        init(_ name: String, _ kind: ElementKind) { (self.name, self.kind) = (name, kind); super.init() }
        override func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim {
            Aim(point: CGPoint(x: 40, y: 20), label: name, context: ActionContext(app: Self.mail, kind: kind, name: name))
        }
    }

    private func assertFile(of app: AppState, lacks words: [String], line: UInt = #line) async throws {
        let text = try await file(app)
        for typed in words { XCTAssertNil(text.range(of: typed, options: .caseInsensitive), "\(typed) is in \(text)", line: line) }
    }

    /// Return belongs to the step, and nobody says it aloud.
    func testASearchIsNotNamedInTheAnswer() async throws {
        let app = try await app(FieldHands("Search", .search), keeps: true)
        saysYes = true
        script("Sure.\n@do type \"swift concurrency\\n\"\n@do done \"Here is what I found for Swift concurrency.\"")
        try await ask(app, "Look that up")
        let entry = try XCTUnwrap(app.diary.book.entries.last)
        XCTAssertEqual(entry.answer, "Sure. Here is what I found for [17 characters].")
        XCTAssertEqual(entry.steps.map(\.words), ["type 18 characters with Return into \"Search\""])
        try await assertFile(of: app, lacks: ["swift concurrency"])
        XCTAssertTrue(app.lastReply.contains("Swift concurrency"), "the panel shows what was said")
        await app.shutdown()
    }

    /// The example that Claude is given. An answer names single lines of it, in any order.
    func testTheLinesOfAListAreNotNamedInTheAnswer() async throws {
        let app = try await app(FieldHands("Note", .area), keeps: true)
        saysYes = true
        script("Sure.\n@do type \"Shopping list\\nOat milk\\nSix eggs\"\n@do done \"Oat milk and six eggs are on your Shopping list.\"")
        try await ask(app, "Write down what I need for pancakes")
        XCTAssertEqual(app.diary.book.entries.last?.answer, "Sure. [8 characters] and [8 characters] are on your [13 characters].")
        try await assertFile(of: app, lacks: ["oat milk", "six eggs", "shopping list"])
        await app.shutdown()
    }

    func testReadingItBackLaterIsNotKeptEither() async throws {
        let app = try await app(keeps: true)
        script("Sure.\n@do type \"Dear Anna, I quit\"\n@do done \"Written.\"", "It says: Dear Anna, I quit.", "Hello.", "It said “Dear Anna, I quit”.")
        try await ask(app, "Write what we talked about to her")
        try await ask(app, "Read it back to me")
        XCTAssertEqual(app.diary.book.entries.last?.answer, "It says: [17 characters].")
        app.macWasLocked()
        XCTAssertEqual(app.conversation.exchanges.count, 2, "the conversation goes on after a lock")
        try await ask(app, "Say hello")
        try await ask(app, "And what did it say?")
        XCTAssertEqual(app.diary.book.entries.last?.answer, "It said “[17 characters]”.")
        try await assertFile(of: app, lacks: ["Dear Anna", "I quit"])
        app.clearHistory()
        script("Dear Anna, I quit.")
        try await ask(app, "Say what I say")
        XCTAssertEqual(app.diary.book.entries.last?.answer, "Dear Anna, I quit.", "a new conversation, and nothing of the old one is in memory")
        await app.shutdown()
    }

    /// The note about it goes into the file, and after a restart to Claude.
    func testTheNoteAboutAStoppedTaskNamesNothingOfIt() async throws {
        let long = "Dear Anna, I have thought about it for a long time and I am going to leave the company in March"
        let hands = FieldHands(long, .area)
        let app = try await app(hands, keeps: true)
        saysYes = true
        try await stop(app, hands, "Write it down", answering: "Sure.\n@do type \"\(long)\"\n@do key cmd+n\n")
        XCTAssertEqual(app.diary.book.entries.last?.steps.first?.words, "type \(long.count) characters into \"[59 characters]…\"")
        try await assertFile(of: app, lacks: ["Dear Anna", "thought about it"])
        await app.shutdown()
    }

    /// Hints that are told later are a part of the answer.
    func testAHintThatIsToldLaterRepeatsNothingEither() async throws {
        let app = try await app(keeps: true)
        script("Sure.\n@do type \"Dear Anna, I quit\"\n@do done \"Written.\"")
        try await ask(app, "Write what we talked about to her")
        app.defaults.set(true, forKey: Switch.hintsFirst.rawValue)
        script("What does T do to a sum?\n@hold\nIt says Dear Anna, I quit.\n@hold\nSo it stays inside.\n")
        try await ask(app, "How do I do exercise 7?")
        app.ask("Another hint")
        try await finish(app)
        XCTAssertEqual(app.diary.book.entries.last?.answer, "What does T do to a sum? It says [17 characters].")
        await app.shutdown()
    }
}
