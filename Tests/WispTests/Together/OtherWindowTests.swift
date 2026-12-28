import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// A task works in one window while the person has another one in front. What is remembered for an app goes by the first, and kept marks by both.
@MainActor
final class OtherWindowTests: TogetherTestCase {
    /// Works in Mail, in a window behind the person's own.
    private final class MailHands: NotedHands, @unchecked Sendable {
        nonisolated(unsafe) var number = 9

        private var mail: WispHandsCore.FrontApp { WispHandsCore.FrontApp(name: "Mail", bundleID: "com.apple.mail", window: "Inbox", windowNumber: number, sight: .behind) }
        override func read() async throws -> ElementList { ElementList(app: mail, elements: []) }
        override func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim { Aim(context: ActionContext(app: mail)) }
    }

    private static let note = "- I sign with Best, Sam"

    // MARK: - A fact for one app

    /// Safari is what they look at, all the time.
    func testTheNoteForMailComesOnceClaudeWorksThere() async throws {
        let hands = MailHands()
        let app = try await wisp(hands)
        try await ask(app, "Remember that in Mail I sign with Best, Sam")
        answer("Sure.\n@do key cmd+n\n", "@do type \"Best, Sam\"\n", "@do done \"It is written.\"", "Friday.")
        try await ask(app, "Tell Anna that I'm late")
        XCTAssertEqual(front, Self.safari)
        XCTAssertEqual(StubAPI.questions.count, 3)
        XCTAssertFalse(try sent(0).prompt.contains(Self.note))
        for index in 1 ... 2 { XCTAssertEqual(try sent(index).prompt.components(separatedBy: Self.note).count, 2, "once with each look at Mail") }
        try await ask(app, "What day is it?")
        XCTAssertFalse(try sent(3).prompt.contains(Self.note), "The question after it is about what is in front again")
        await app.shutdown()
    }

    /// What Wisp typed is out of the list, and what it remembers is not in there.
    func testTheListOfQuestionsHasNeitherTheNoteNorWhatWasTyped() async throws {
        let app = try await wisp(MailHands())
        try await ask(app, "Remember that in Mail I sign with Best, Sam")
        answer("Sure.\n@do type \"Dear Anna, I am late. Best, Sam\"\n@do done \"It says: Dear Anna, I am late. Best, Sam\"")
        try await ask(app, "Tell Anna that I'm late")
        let entry = try XCTUnwrap(app.diary.book.entries.last)
        XCTAssertFalse("\(entry)".contains("Best, Sam"), "\(entry)")
        await app.shutdown()
    }

    /// "This app" is the one that the person sees.
    func testThisAppIsNotTheOneOfTheTask() async throws {
        let hands = MailHands(commandTime: .seconds(30))
        let app = try await wisp(hands, hearing: "Remember that in this app I use dark mode")
        answer("Sure.\n@do key cmd+n\n")
        app.ask("Make a mail")
        try await eventually("it acts") { app.isActing }
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
        try await eventually("it is kept") { !app.memory.kept.isEmpty }
        XCTAssertTrue(app.isActing)
        XCTAssertEqual(app.memory.kept.places.map(\.app), ["Safari"])
        await app.shutdown()
    }

    // MARK: - A kept mark

    private func withKeptMark(_ hands: NotedHands) async throws -> AppState {
        let window = CGRect(x: 0, y: 0, width: 1512, height: 940)
        desk.withLock { $0 = [DeskWindow(number: 7, process: 100, frame: window, title: "Shop"), DeskWindow(number: 9, process: 200, frame: window, title: "Inbox")] }
        let app = try await wisp(hands)
        answer(Self.ring, "Sure.\n@do key cmd+n\n@do done \"It is there.\"")
        try await ask(app, "Where is Share?")
        try await ask(app, "Keep that there")
        app.drawings.looked(at: desk.withLock { $0 } ?? [])
        XCTAssertEqual(marks(app), ["Share"])
        return app
    }

    func testAStepInAnotherWindowLeavesTheMark() async throws {
        let hands = MailHands()
        let app = try await withKeptMark(hands)
        try await ask(app, "Make a mail")
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertEqual(marks(app), ["Share"])
        await app.shutdown()
    }

    func testAStepInItsWindowTakesTheMark() async throws {
        let hands = MailHands()
        hands.number = 7
        let app = try await withKeptMark(hands)
        try await ask(app, "Make a mail")
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertEqual(marks(app), [])
        await app.shutdown()
    }

    /// Reading changes nothing, and brings no new pictures. A scroll by a short command moves what is under the mark.
    func testReadingThePageLeavesTheMarkAndScrollingTakesIt() async throws {
        desk.withLock { $0 = [DeskWindow(number: 7, process: 100, frame: CGRect(x: 0, y: 0, width: 1512, height: 940), title: "Shop")] }
        let app = try await wisp(pages: NotedPages("Page: Shop\n\n# Refunds\nYou have 30 days."))
        answer(Self.ring, "Let me look.\n@do read page\n", "You have 30 days.")
        try await ask(app, "Where is Share?")
        try await ask(app, "Keep that there")
        app.drawings.looked(at: desk.withLock { $0 } ?? [])
        try await ask(app, "How long can I return it?")
        XCTAssertEqual(StubAPI.questions.count, 3)
        XCTAssertEqual(marks(app), ["Share"])
        for index in 1 ... 2 {
            let sent = try sent(index)
            XCTAssertTrue((sent.earlier + [sent.prompt]).joined().contains("The person keeps these marks of yours"), "with look \(index)")
        }
        app.ask("scroll down")
        try await eventually("it scrolled, and the mark went with it") { app.phase == .idle && self.marks(app) == [] }
        await app.shutdown()
    }
}
