import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// "Undo that" is about what was done last. In the person's own app Wisp only presses Command+Z when that was done there.
@MainActor
final class UndoThatTests: DiaryTestCase {
    private static let reply = "@board text \"To Anna\"\n@text \"Friday works, and I will bring the slides.\"\nIt says yes."
    private static let long = "@board text \"Trip\"\n" + (1 ... 60).map { "@text \"- Thing \($0)\"\n" }.joined() + "Sixty things."
    private let hands = NotedHands()

    private func say(_ words: String, _ app: AppState, about screen: Bool = false) -> OwnAnswer? {
        app.ownAnswer(to: Sentence(text: words, isAboutScreen: screen, pointer: CGPoint(x: 700, y: 500)))
    }

    private func texts(_ app: AppState) -> [String] { app.drawings.boards.compactMap(\.page?.plainText) }

    private func app(after questions: (String, String)...) async throws -> AppState {
        let app = try await app(hands, keeps: true)
        script(questions.map(\.1))
        for (question, _) in questions { try await ask(app, question) }
        return app
    }

    private func script(_ replies: [String]) {
        StubAPI.script(replies.map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
    }

    // MARK: - A text that was changed

    func testATextThatWasChangedIsPutBack() async throws {
        let app = try await app(after: ("Write me a reply to this", Self.reply), ("Make it shorter", "@text 1 \"Friday works.\"\nIt is shorter now."))
        XCTAssertEqual(texts(app), ["Friday works."])
        XCTAssertEqual(say("Undo that", app), .says("It's back as it was."))
        XCTAssertEqual(texts(app), ["Friday works, and I will bring the slides."])
        XCTAssertEqual(app.shelf.entries.compactMap(\.page?.plainText), texts(app), "the shelf has what is on the screen")
        XCTAssertNil(say("Undo that", app), "there is nothing more that Wisp could put back")
        XCTAssertEqual(hands.performed, [])
        await app.shutdown()
    }

    /// The board may have been moved or pinned since. Only what is written on it goes back.
    func testItStaysWhereItWasPut() async throws {
        let app = try await app(after: ("Write me a reply to this", Self.reply), ("Make it shorter", "@text 1 \"Friday works.\"\nIt is shorter now."))
        let id = app.drawings.boards[0].id
        app.drawings.move(id, to: CGPoint(x: 40, y: 200))
        app.drawings.togglePin(id)
        let corner = CGPoint(x: app.drawings.boards[0].frame.minX, y: app.drawings.boards[0].frame.maxY)
        XCTAssertNotNil(say("Undo that", app))
        XCTAssertEqual(CGPoint(x: app.drawings.boards[0].frame.minX, y: app.drawings.boards[0].frame.maxY), corner)
        XCTAssertTrue(app.drawings.boards[0].isPinned)
        await app.shutdown()
    }

    func testATextOnTwoSheetsComesBackWhole() async throws {
        let app = try await app(after: ("Write me a packing list", Self.long), ("Only the tent", "@board text \"Trip\"\n@text \"- Tent\"\nJust that."))
        XCTAssertEqual(texts(app), ["- Tent"])
        XCTAssertNotNil(say("Undo that", app))
        XCTAssertEqual(app.drawings.boards.count, 2)
        XCTAssertEqual(ContinuedText.page(of: ContinuedText.sheets(of: app.drawings.boards[0], among: app.drawings.boards)).lines.count, 60)
        await app.shutdown()
    }

    /// The sheet that was added goes from the shelf, too, or copying the text from there would still have its lines.
    func testASheetThatWasAddedGoesAgain() async throws {
        let app = try await app(after: ("Only the tent", "@board text \"Trip\"\n@text \"- Tent\"\nJust that."), ("Now all of it", Self.long))
        XCTAssertEqual(app.drawings.boards.count, 2)
        XCTAssertNotNil(say("Undo that", app))
        XCTAssertEqual(texts(app), ["- Tent"])
        XCTAssertEqual(app.shelf.entries.compactMap(\.page?.plainText), ["- Tent"])
        await app.shutdown()
    }

    // MARK: - What Claude has to find out

    func testWhateverElseWispDidIsForClaude() async throws {
        let app = try await app(after: ("Write me a reply to this", Self.reply))
        XCTAssertNil(say("Undo that", app), "a text that was not there before")
        for sentence in ["Copy that", "Write your answers", "Talk to me again", "Show my boards", "Hints first"] {
            XCTAssertNotNil(say(sentence, app), sentence)
            for undo in ["Undo that", "undo it", "Undo this please"] { XCTAssertNil(say(undo, app), "\(undo) after \(sentence)") }
        }
        XCTAssertEqual(hands.performed, [])
        await app.shutdown()
    }

    func testWhatWasCircledIsForClaude() async throws {
        let app = try await app(after: ("What is this?", "A form."))
        XCTAssertNil(say("Undo this", app, about: true))
        app.cancel()
        XCTAssertEqual(hands.performed, [])
        await app.shutdown()
    }

    /// Command+Z would undo something in the window that they have in front, and Wisp has worked in another one.
    func testATaskInAnotherWindowIsForClaude() async throws {
        let app = try await app(hands, keeps: true)
        app.drawings.frontApp = { 100 }
        let type = HandCommand.type(text: "Milk", into: nil)
        for (what, command, pid, sight, isKey) in [
            ("in front", type, 100, Sight.inFront, true), ("behind", type, 100, .behind, false), ("another app came to the front", type, 200, .inFront, false),
            ("nothing that a key takes back", .open("Notes"), 100, .inFront, false),
        ] as [(String, HandCommand, Int32, Sight, Bool)] {
            app.hands.log.begin()
            let notes = WispHandsCore.FrontApp(name: "Notes", bundleID: "com.apple.Notes", window: "Groceries", pid: pid, sight: sight)
            app.hands.log.note(.began(command, Aim(context: ActionContext(app: notes))))
            app.hands.log.note(.ended(hasWorked: true))
            app.hands.log.end(.finished)
            XCTAssertEqual(app.isUndoElsewhere(Sentence(text: "Undo that")), !isKey, what)
            XCTAssertFalse(app.isUndoElsewhere(Sentence(text: "undo")), what)
        }
        await app.shutdown()
    }

    // MARK: - What is still done at once

    func testItIsTheKeyWhenTheLastThingWasDoneInFront() async throws {
        let app = try await app(after: ("Select all", "Sure.\n@do key cmd+a\n@do done \"Done.\""))
        for (count, sentence) in ["Undo that", "undo", "press command Z", "Undo that"].enumerated() {
            XCTAssertEqual(say(sentence, app), .done, sentence)
            try await eventually(sentence) { self.hands.performed.count == count + 2 && app.phase == .idle }
        }
        await app.shutdown()
    }

    /// Whoever says no more than "undo" means the app in front, and so does a shortcut by its name. After either, "that" is there as well.
    func testABareUndoIsAlwaysTheKey() async throws {
        let app = try await app(after: ("Write me a reply to this", Self.reply))
        for (count, sentence) in ["undo", "Undo that", "press command Z"].enumerated() {
            XCTAssertEqual(say(sentence, app), .done, sentence)
            try await eventually(sentence) { self.hands.performed.count == count + 1 && app.phase == .idle }
        }
        await app.shutdown()
    }
}
