import WispCore
import XCTest
@testable import Wisp

/// The switch in the panel, and the keys of the window. The windows are never shown.
@MainActor
final class DiaryRowTests: ShortcutAppCase {
    private static let title = "Keep my questions"

    func testTheSwitchIsBehindMoreAndOffAtFirst() async throws {
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        XCTAssertFalse(texts(in: window).contains(Self.title))
        app.isShowingMore = true
        XCTAssertEqual(texts(in: window).filter { $0 == Self.title }.count, 1)
        let height = window.frame.height
        app.diary.turnOn()
        app.rows.question = .deleteQuestions
        XCTAssertTrue(texts(in: window).contains("Delete what is there?"))
        XCTAssertEqual(window.frame.height, height, "the panel keeps its height")
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// Beside the boards, always in sight, and only as long as questions are kept.
    func testTheListIsOneClickAway() async throws {
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        XCTAssertTrue(texts(in: window).contains("Boards"))
        XCTAssertFalse(texts(in: window).contains("Questions"), "there is nothing to show")
        var shown = 0
        app.diary.onShow = { shown += 1 }
        app.diary.turnOn()
        press("Questions", in: window)
        XCTAssertEqual(shown, 1)
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// As VoiceOver presses it.
    private func press(_ label: String, in window: NSWindow) {
        func find(_ element: Any, _ depth: Int = 0) -> NSObject? {
            guard depth < 40, let element = element as? NSObject else { return nil }
            func ask(_ name: String) -> Any? { element.responds(to: NSSelectorFromString(name)) ? element.value(forKey: name) : nil }
            let isButton = (ask("accessibilityRole") as? String) == "AXButton"
            if isButton, ask("accessibilityLabel") as? String == label || ask("accessibilityTitle") as? String == label { return element }
            return (ask("accessibilityChildren") as? [Any] ?? []).lazy.compactMap { find($0, depth + 1) }.first
        }
        _ = texts(in: window)  // the elements are only made when somebody asks for them
        guard let button = window.contentView.flatMap({ find($0) }) else { return XCTFail("there is no button \(label)") }
        button.perform(NSSelectorFromString("accessibilityPerformPress"))
    }

    /// The same line and the same row that boards have.
    func testForgetConversationSaysHowManyQuestionsGoAndBringsThemBack() async throws {
        let app = try app()
        app.diary.turnOn()
        for question in ["Where is Save?", "Where is Open?"] {
            app.diary.begin(question)
            app.diary.end(answer: "Up here.", steps: [], ending: .answered, note: nil)
        }
        app.hasMemory = true
        app.isPanelOpen = true
        let window = panel(app)
        XCTAssertTrue(texts(in: window).contains("Also deletes 2 questions from this conversation."), "\(texts(in: window))")
        press("Forget conversation", in: window)
        XCTAssertEqual(app.diary.book.entries, [])
        XCTAssertTrue(texts(in: window).contains("2 questions deleted."), "\(texts(in: window))")
        press("Undo", in: window)
        XCTAssertEqual(app.diary.book.entries.map(\.question), ["Where is Save?", "Where is Open?"])
        XCTAssertFalse(texts(in: window).contains("2 questions deleted."))
        app.isPanelOpen = false
        await app.shutdown()
    }

    func testThePanelOffersWhatWasPutAside() async throws {
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        app.typed.text = "And how do I"
        XCTAssertFalse(texts(in: window).contains { $0.hasPrefix("Put aside") })
        app.typed.put("Where is Save?")
        XCTAssertTrue(texts(in: window).contains("Put aside: And how do I"), "\(texts(in: window))")
        press("Put your text back into the field", in: window)
        XCTAssertEqual(app.typed.text, "And how do I")
        XCTAssertFalse(texts(in: window).contains { $0.hasPrefix("Put aside") })
        app.isPanelOpen = false
        await app.shutdown()
    }

    private func key(_ code: UInt16, _ characters: String, _ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
        ))
    }

    func testTheWindowHandsItsKeysToTheList() async throws {
        let app = try app()
        app.diary.turnOn()
        app.diary.begin("Where is Save?")
        app.diary.end(answer: "Up here.", steps: [], ending: .answered, note: nil)
        let model = DiaryModel(state: app)
        var (asked, closed) = ([String](), 0)
        (model.onAsk, model.onClose) = ({ asked += [$0] }, { closed += 1 })
        let panel = DiaryPanel(model)
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel), "the app in front stays in front")
        panel.startSearching()
        XCTAssertNotNil(panel.firstResponder as? NSTextView, "typing goes to the search at once")
        panel.sendEvent(try key(125, "\u{F701}", [.function, .numericPad]))
        XCTAssertEqual(model.selection?.question, "Where is Save?")
        panel.sendEvent(try key(36, "\r"))
        XCTAssertEqual(asked, ["Where is Save?"])
        panel.sendEvent(try key(53, "\u{1B}"))
        XCTAssertEqual(closed, 1)
        panel.close()
        await app.shutdown()
    }
}
