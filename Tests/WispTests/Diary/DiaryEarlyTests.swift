import WispCore
import XCTest
@testable import Wisp

/// The list of questions and the head start: what was only tried is no question, and a conversation from before a restart changes nothing.
@MainActor
final class DiaryEarlyTests: EarlyTestCase {
    private func keepingApp(_ words: String, isOn: Bool = true) throws -> AppState {
        try settings().set(true, forKey: Diary.switchKey)
        return try app(words, isOn: isOn)
    }

    func testAnEarlyQuestionThatWasDroppedIsNone() async throws {
        let app = try keepingApp("make a new message in Mail")
        answer("The red one.", "The blue one.")
        try await hold(app) {
            XCTAssertEqual(StubAPI.questions.count, 1)
            XCTAssertEqual(app.diary.book.entries, [], "nobody has let go of the keys")
            mac.front = "2/9"
        }
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertEqual(app.diary.book.entries.map(\.answer), ["The blue one."])

        ears.script = Self.script("where do I find the chart button")
        app.beginListening()
        try await pass(Self.longHold)
        XCTAssertEqual(StubAPI.questions.count, 3)
        app.abandonListening()  // a shortcut of another app
        try await pass(200)
        XCTAssertEqual(app.diary.book.entries.count, 1)
        await app.shutdown()
    }

    /// The early question has the conversation and the note as well, or it would be thrown away each time.
    func testAnEarlyQuestionCountsAfterARestart() async throws {
        let kept = folder.appending(path: "questions", directoryHint: .isDirectory)
        try settings().set(true, forKey: Diary.switchKey)
        let earlier = Diary(folder: kept)
        earlier.connect(to: try settings()) { _ in false }
        try await eventually("it was read") { earlier.isLoaded }
        earlier.begin("Send this to Anna")
        earlier.end(answer: "Okay, I left it.", steps: [], ending: .declined, note: "A note about the last task.")
        await earlier.settle()

        let app = try app("where do I find the chart button")
        let diary = Diary(folder: kept)
        // As `connectDiary` does it. The one of the app has no folder.
        var recalled: DiaryBook?
        diary.connect(to: try settings()) { recalled = $0; return true }
        try await eventually("it was read") { diary.isLoaded }
        let book = try XCTUnwrap(recalled)
        app.conversation = book.talk.compactMap(\.exchange).reduce(Conversation()) { $0.adding($1) }
        app.hands.log.recall(book.note?.text)
        try await hold(app) { XCTAssertEqual(StubAPI.questions.count, 1) }
        XCTAssertEqual(StubAPI.questions.count, 1, "the early one counts")
        XCTAssertEqual(try sent(0).earlier, ["user: Send this to Anna", "assistant: Okay, I left it."])
        let prompt = try sent(0).prompt
        XCTAssertTrue(prompt.contains("A note about the last task."), prompt)
        await app.shutdown()
    }
}
