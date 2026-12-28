import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Wisp shows something in the window that the person looks at, and does something in another one behind it. What is marked goes with its own window only.
@MainActor
final class BehindDrawingTests: TogetherTestCase {
    /// Works in Mail, behind the shop that the person looks at.
    private final class MailHands: NotedHands, @unchecked Sendable {
        nonisolated(unsafe) var number = 9
        /// How many steps are done before the person comes to that window.
        nonisolated(unsafe) var comesAfter = Int.max

        private var mail: WispHandsCore.FrontApp {
            WispHandsCore.FrontApp(name: "Mail", bundleID: "com.apple.mail", window: "Inbox", windowNumber: number, sight: performed.count < comesAfter ? .behind : .inFront)
        }
        override func read() async throws -> ElementList { ElementList(app: mail, elements: []) }
        override func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim {
            if case .open = command { Aim(label: "Notes") } else { Aim(context: ActionContext(app: mail)) }
        }
    }

    private static let sentences = ["The button for that is up here.", "And this one brings it back.", "I put it on your list."]
    private static let export = "@circle 600 500 80 40 \"Export\"\n"
    /// Two marks with their sentences, and then something to do.
    private static func answer(_ steps: String) -> String {
        ring.components(separatedBy: "\n")[0] + "\n" + sentences[0] + "\n" + export + sentences[1] + "\n" + steps
    }
    private static let steps = "@do key cmd+n\n@do type \"Milk\"\n"

    private let hands = MailHands()

    private func opened() async throws -> AppState {
        let window = CGRect(x: 0, y: 0, width: 1512, height: 940)
        desk.withLock { $0 = [DeskWindow(number: 7, process: 100, frame: window, title: "Shop"), DeskWindow(number: 9, process: 200, frame: window, title: "Inbox")] }
        voice = patient(0.9)
        return try await wisp(hands)
    }

    /// All labels that could be seen, in their order, until the answer is over.
    private func seen(_ app: AppState) async throws -> [String] {
        var seen: [String] = []
        try await eventually("it is over", within: 20) {
            if let label = self.marks(app).last, seen.last != label { seen += [label] }
            return app.phase == .idle
        }
        return seen
    }

    /// Claude writes and acts within two seconds, long before anybody has heard the words about the first mark.
    func testWhatWaitsForItsWordsComesAlthoughAStepIsDoneBehind() async throws {
        let app = try await opened()
        answer(Self.answer(Self.steps), Self.ring + "@point 300 300 \"Gone\"\n@do done \"\(Self.sentences[2])\"")
        app.ask("Where are both buttons? And put milk on my list")
        let labels = try await seen(app)
        XCTAssertEqual(hands.performed.count, 2)
        XCTAssertEqual(labels, ["Share", "Export"])
        XCTAssertEqual(heard.all.prefix(2), Self.sentences.prefix(2))
        XCTAssertEqual(companion.drawn, 2, "The second reply knows only the window behind, so nothing of it is marked")
        XCTAssertFalse(companion.calls.contains("fly to Gone"))
        XCTAssertEqual(marks(app), ["Export"], "It stays as long as ever")
        await app.shutdown()
    }

    /// Whatever a task finds out is to be seen as well. A mark cannot be, so Claude hears that before it writes one.
    func testClaudeIsToldThatOnlyABoardCanBeSeen() async throws {
        for isDrawing in [true, false] {
            StubAPI.reset()
            StubAPI.script([Self.steps, "It says Friday."].map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
            let app = try await opened()
            app.defaults.set(isDrawing, forKey: Switch.drawings.rawValue)
            try await ask(app, "Look up when Anna comes")
            XCTAssertEqual(StubAPI.questions.count, 2)
            XCTAssertFalse(try sent(0).prompt.contains(AppState.noteForBehind), "They look at what is in front")
            XCTAssertEqual(try sent(1).prompt.hasSuffix(AppState.noteForBehind), isDrawing)
            app.defaults.set(true, forKey: Switch.drawings.rawValue)
            await app.shutdown()
        }
    }

    /// What opens behind changes nothing in front.
    func testAnAppThatOpensBehindTakesNoMarks() async throws {
        let app = try await opened()
        answer(Self.answer("@do open \"Notes\"\n" + Self.steps + "@do done \"\(Self.sentences[2])\""))
        app.ask("Where are both buttons? And put milk on my list")
        let labels = try await seen(app)
        XCTAssertEqual(hands.performed.count, 3)
        XCTAssertEqual(labels, ["Share", "Export"])
        await app.shutdown()
    }

    /// They want to see it, so it lies over the marks in a moment. The same goes for a page in the browser that they look at.
    func testWhatComesToTheFrontTakesThem() async throws {
        for (question, step) in [("Where are both buttons? And open Notes", "@do open \"Notes\"\n"), ("Where are both buttons? And look up milk", "@do open \"https://example.com\"\n")] {
            StubAPI.reset()
            let app = try await opened()
            answer(Self.answer(step + "@do wait 0.3\n@do done \"\(Self.sentences[2])\""))
            app.ask(question)
            try await eventually("it was opened") { self.hands.performed.last?.contains("open") == true }
            XCTAssertEqual(marks(app), [], question)
            XCTAssertTrue(app.drawings.answer.queue.isEmpty, question)
            app.cancel()
            await app.shutdown()
        }
    }

    /// They have gone to Mail's window in the meantime, or the marks were in there from the start.
    func testAStepInItsOwnWindowTakesAMarkAndWhatWaits() async throws {
        hands.number = 7
        let app = try await opened()
        answer(Self.answer(Self.steps + "@do done \"\(Self.sentences[2])\""))
        app.ask("Where are both buttons? And make a new one")
        try await eventually("it was done") { self.hands.performed.count == 2 }
        XCTAssertEqual(marks(app), [])
        XCTAssertTrue(app.drawings.answer.queue.isEmpty)
        try await finish(app)
        XCTAssertEqual(marks(app), [])
        await app.shutdown()
    }

    /// The same for a place that the companion only flies to.
    func testAPlaceThatWaitsGoesWithItsWindowAndWithNoOther() async throws {
        for (number, isThere) in [(7, false), (9, true)] {
            StubAPI.reset()
            companion.forget()
            hands.number = number
            let app = try await opened(), before = hands.performed.count
            StubAPI.script([[Self.answer(Self.steps + "@point 300 300 \"Last\"\n@do done \"\(Self.sentences[2])\"").replacingOccurrences(of: "@circle 600 500 80 40", with: "@point 600 500")
                .replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")]])
            app.ask("Where are both buttons? And put milk on my list")
            try await eventually("it was done") { self.hands.performed.count == before + 2 }
            try await finish(app)
            XCTAssertEqual(companion.calls.contains("fly to Export"), isThere, "\(number): \(companion.calls)")
            XCTAssertEqual(companion.calls.contains("fly to Last"), isThere, "It was written after the steps, for the same picture")
            await app.shutdown()
        }
    }

    /// They have come over to see how it goes, and Claude sees the same as they do again.
    func testOnceTheyAreThereItIsMarkedAsEver() async throws {
        hands.comesAfter = 2
        let app = try await opened()
        answer("Sure.\n" + Self.steps, "@circle 300 300 80 40 \"Send\"\nHere you send it.")
        try await ask(app, "Put milk on my list")
        XCTAssertEqual(marks(app), ["Send"])
        await app.shutdown()
    }

    /// Nobody knows which window a mark stands on, so it goes, as it always did.
    func testWithoutTheWindowsAStepTakesThemAll() async throws {
        let app = try await opened()
        desk.withLock { $0 = nil }
        answer(Self.answer(Self.steps + "@do done \"\(Self.sentences[2])\""))
        app.ask("Where are both buttons? And put milk on my list")
        try await eventually("it was done") { self.hands.performed.count == 2 }
        XCTAssertEqual(marks(app), [])
        XCTAssertTrue(app.drawings.answer.queue.isEmpty)
        try await finish(app)
        await app.shutdown()
    }
}
