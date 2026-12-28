import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// What asks, with an answer that waits, kept marks, a hidden companion and what is forgotten. Until somebody says yes nothing has changed on the
/// screen, so nothing that is shown there goes.
@MainActor
final class AsksTogetherTests: TogetherTestCase {
    private static let window = DeskWindow(number: 7, process: 100, frame: CGRect(x: 0, y: 0, width: 1512, height: 940), title: "Inbox")
    private static let terminal = WispHandsCore.FrontApp(name: "Terminal", bundleID: "com.apple.Terminal")
    /// The button under the focus is called Send.
    private let hands = NotedHands()

    private func talking(_ app: AppState) async throws {
        (StubAPI.answer, StubAPI.pace) = (["@circle 100 100 80 40 \"Share\"\nFirst this. "] + Array(repeating: "Then that. ", count: 100), 0.3)
        app.ask("How does it work?")
        try await eventually("it talks") { self.heard.all.contains("First this.") && app.phase == .speaking }
    }

    private func goesOn(_ app: AppState, line: UInt = #line) async throws {
        let said = heard.all.count
        try await eventually("it goes on (line \(line))") { app.phase == .speaking && self.heard.all.count > said + 1 }
    }

    /// Keeps a ring in the window in front. The later replies are for the questions after that.
    private func keepRing(_ app: AppState, _ later: String = "") async throws {
        let window = Self.window
        desk.withLock { $0 = [window] }
        answer(Self.ring, later, later)
        try await ask(app, "Where is Share?")
        try await ask(app, "Keep that there")
        app.drawings.looked(at: [window])
        XCTAssertEqual(marks(app), ["Share"])
    }

    // MARK: - Short commands

    /// "Press Return" would send. After a no the answer goes on as if nobody had said anything.
    func testAKeyBesideAnAnswerThatIsTurnedDownLeavesEverythingAsItWas() async throws {
        let app = try await wisp(hands, hearing: "Press Return")
        var shown: [[String]] = []
        onAsked = { [weak self, weak app] in if let self, let app { shown += [self.marks(app)] } }
        try await talking(app)
        try await talkInTheMiddle(app)
        try await eventually("it asked") { self.questions.count == 1 }
        try await goesOn(app)
        XCTAssertEqual(shown, [["Share"]])
        XCTAssertEqual(marks(app), ["Share"])
        XCTAssertFalse(app.hasMovedPage)
        XCTAssertEqual(app.notice, "Okay, I left it.")
        XCTAssertNil(app.ownDeed, "Nothing was pressed that could be undone")
        XCTAssertEqual(hands.performed, [])
        saysYes = true
        try await talkInTheMiddle(app)
        try await eventually("it was pressed") { self.hands.performed.count == 1 }
        try await goesOn(app)
        XCTAssertEqual(shown, [["Share"], ["Share"]])
        XCTAssertEqual(marks(app), [])
        XCTAssertTrue(app.hasMovedPage)
        app.cancel()
        await app.shutdown()
    }

    private func talkInTheMiddle(_ app: AppState) async throws {
        app.beginListening()
        try await Task.sleep(for: .milliseconds(700))
        app.finishListening()
    }

    func testAClickThatIsTurnedDownLeavesTheKeptMarks() async throws {
        let app = try await wisp(hands)
        try await keepRing(app)
        for isYes in [false, true] {
            saysYes = isYes
            XCTAssertEqual(app.ownAnswer(to: Sentence(text: "Click", pointer: pointer, isSpoken: true)), .done)
            try await eventually("it is over") { self.questions.count == (isYes ? 2 : 1) && app.phase == .idle && !app.drawings.isActing }
            try await eventually("clicked: \(isYes)") { self.marks(app) == (isYes ? [] : ["Share"]) && self.hands.performed.count == (isYes ? 1 : 0) }
        }
        await app.shutdown()
    }

    // MARK: - Steps of Claude's

    /// What the question is about stays in view, also what was kept there, and goes with the click.
    func testKeptMarksOfItsWindowStayUntilTheYes() async throws {
        let app = try await wisp(hands)
        try await keepRing(app, "Sure.\n" + Self.answerToSend)
        var shown: [[String]] = []
        onAsked = { [weak self, weak app] in if let self, let app { shown += [self.marks(app)] } }
        for isYes in [false, true] {
            saysYes = isYes
            try await ask(app, "Send it")
            XCTAssertEqual(marks(app), isYes ? [] : ["Share"])
        }
        XCTAssertEqual(shown, [["Share"], ["Share"]])
        await app.shutdown()
    }

    /// The question names the button, because nobody flies there, and what came of it is said.
    func testHiddenItAsksAndSaysWhatCameOfIt() async throws {
        let app = try await wisp(hands)
        app.isHidden = true
        answer("Sure.\n" + Self.answerToSend)
        try await ask(app, "Send it")
        XCTAssertEqual(questions, ["“Send” in Mail (Inbox) sends this. Go ahead?"])
        XCTAssertEqual(heard.all, ["Sure.", "Okay, I left it and stopped there."])
        await app.shutdown()
    }

    // MARK: - The command in the question

    /// Somebody has typed it, or Claude has: it stands in the window that asks and nowhere else, and is gone with the conversation.
    func testTheCommandIsNowhereAfterwards() async throws {
        let line = "sudo dscacheutil -flushcache"
        let terminal = Self.terminal
        let hands = TerminalHands(terminal)
        let app = try await wisp(hands)
        app.isHidden = true
        answer("Sure.\n@do type \"\(line)\\n\"\n@do done \"It is empty.\"")
        try await ask(app, "Make my internet faster")
        XCTAssertEqual(questions.count, 1)
        XCTAssertTrue(try XCTUnwrap(questions.first).contains(line))
        let written = try await files(app)
        XCTAssertTrue(written.contains("Make my internet faster"))
        for text in [written, app.report().text, app.notice ?? "", app.lastReply, app.hands.log.note ?? ""] + heard.all { XCTAssertFalse(text.contains("dscacheutil"), text) }
        XCTAssertNotNil(app.hands.log.lastQuestion)
        app.clearHistory()
        XCTAssertNil(app.hands.log.lastQuestion)
        await app.shutdown()
    }
}

/// Text goes into a terminal here.
private final class TerminalHands: NotedHands, @unchecked Sendable {
    private let app: WispHandsCore.FrontApp

    init(_ app: WispHandsCore.FrontApp) {
        self.app = app
        super.init()
        front = { app }
    }

    override func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim { Aim(context: ActionContext(app: app, kind: .area)) }
}
