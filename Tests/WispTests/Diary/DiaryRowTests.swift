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
        let off = texts(in: window)
        XCTAssertEqual(off.filter { $0 == Self.title }.count, 1)
        XCTAssertTrue(off.contains("Wisp forgets them when it quits."))
        XCTAssertFalse(off.contains("Questions"), "there is nothing to show")
        let height = window.frame.height
        app.diary.turnOn()
        let on = texts(in: window)
        XCTAssertTrue(on.contains("None kept yet.") && on.contains("Questions"), "\(on)")
        XCTAssertEqual(window.frame.height, height, "the panel keeps its height")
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
