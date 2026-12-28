import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// The line about cost belongs to the answer above it, whatever Wisp says or does by itself since.
@MainActor
final class CostBesideTests: TogetherTestCase {
    private func cost(_ app: AppState) -> String? { app.record.cost?.words(in: Locale(identifier: "en_US")) }

    private static func reply(_ text: String) -> CountedAPI.Reply {
        CountedAPI.Reply(text: text.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " "))
    }

    func testAnAnswerOfItsOwnLeavesTheLineAndAddsNothing() async throws {
        let app = try await wisp(session: CountedAPI.session(Self.reply(Self.ring)))
        try await ask(app, "Where is Share?")
        let before = try XCTUnwrap(cost(app))
        XCTAssertEqual(before, "1 look, 6,200 tokens")
        for sentence in [
            "Keep that there", "Remember that I use Arc", "Undo that", "Clear that", "Hide yourself", "Come back", "Write your answers", "Remember that my password is hunter2", "next tab",
        ] {
            try await ask(app, sentence)
            XCTAssertEqual(cost(app), before, sentence)
            XCTAssertEqual(app.lastQuestion, "Where is Share?", sentence)
            XCTAssertTrue(app.report().text.contains("Claude was not asked."), "\(sentence): \(app.report().text)")
        }
        XCTAssertEqual(CountedAPI.questions.count, 1)
        await app.shutdown()
    }

    /// Reading a page is a look more, because Claude is asked again, also if a note of the memory goes along.
    func testAPageThatWasReadCounts() async throws {
        let app = try await wisp(
            pages: NotedPages("Page: Shop\n\n# Refunds\nYou have 30 days."),
            session: CountedAPI.session(Self.reply("Let me look.\n@do read page\n"), Self.reply("You have 30 days."))
        )
        try await ask(app, "Remember that I'm a beginner")
        try await ask(app, "How long can I return it?")
        XCTAssertTrue(app.lastReply.hasPrefix("Let me look.") && app.lastReply.hasSuffix("You have 30 days."), app.lastReply)
        XCTAssertEqual(cost(app), "2 looks, 12,000 tokens")
        await app.shutdown()
    }

    /// A page that the question brings along costs no look.
    func testAPageThatComesAlongIsOneLook() async throws {
        let app = try await wisp(pages: NotedPages("Page: Shop\n\n# Refunds\nYou have 30 days."), session: CountedAPI.session(Self.reply("You have 30 days.")))
        try await ask(app, "Summarize this page")
        XCTAssertEqual(cost(app), "1 look, 6,200 tokens")
        await app.shutdown()
    }

    /// From the list into the field, and from there like any typed question.
    func testAQuestionFromTheListIsCountedAnew() async throws {
        let app = try await wisp(session: CountedAPI.session(Self.reply("Up here."), Self.reply("@do key cmd+n\n"), Self.reply("@do done \"There.\""), Self.reply("Up here.")))
        let door = DiaryDoor(state: app, onOpen: { _ in }, onClose: {}, onAsk: {})
        try await ask(app, "Where is Save?")
        try await ask(app, "Make a note")
        XCTAssertEqual(cost(app), "2 looks, 12,000 tokens")
        door.open()
        door.model?.ask(app.diary.book.entries[0])
        XCTAssertEqual(cost(app), "2 looks, 12,000 tokens", "It is in the field, and nobody has asked it yet")
        try await ask(app, try XCTUnwrap(app.typed.take()))
        XCTAssertEqual(app.lastQuestion, "Where is Save?")
        XCTAssertEqual(cost(app), "1 look, 6,200 tokens")
        await app.shutdown()
    }

    /// After a restart the last answer is there again, and nobody knows any more what it took.
    func testAfterARestartThereIsNoLine() async throws {
        let first = try await wisp(session: CountedAPI.session(Self.reply("Up here.")))
        try await ask(first, "Where is Save?")
        await first.shutdown()
        let app = try await wisp(session: CountedAPI.session(Self.reply("Up here.")))
        XCTAssertEqual(app.lastReply, "Up here.")
        XCTAssertNil(cost(app))
        await app.shutdown()
    }

    /// The model that steps in says so where it can be seen.
    func testWhoStepsInIsWrittenWhenNobodyCanHearIt() async throws {
        isMuted.withLock { $0 = true }
        let app = try await wisp(session: CountedAPI.session(.refusal(529, "overloaded_error", "x"), .refusal(529, "overloaded_error", "x"), Self.reply("Up here.")))
        app.isHidden = true
        try await ask(app, "Where is Save?")
        XCTAssertEqual(written, ["Balanced is too busy, so this is Fast.", "Up here."])
        XCTAssertEqual(app.diary.book.entries.last?.answer, "Up here.")
        await app.shutdown()
    }

    /// The report says what else could be the reason that nothing is seen or heard, and names no microphone.
    func testTheReportKnowsTheSwitchesOfTheOtherParts() async throws {
        let app = try await wisp()
        func value(_ name: String) -> String? {
            app.report().text.components(separatedBy: "\n").first { $0.hasPrefix(name) }.map { $0.dropFirst(name.count).trimmingCharacters(in: .whitespaces) }
        }
        XCTAssertEqual(value("Beside the pointer"), "shown")
        app.isHidden = true
        XCTAssertEqual([value("Beside the pointer"), value("Listens with"), value("List of questions")], ["hidden", "the Mac's microphone", "on"])
        XCTAssertEqual(value("Claude Code uses Wisp"), "off")
        await app.shutdown()
    }
}
