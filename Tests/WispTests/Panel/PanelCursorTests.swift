import AppKit
import SwiftUI
import XCTest
@testable import Wisp

/// Open the panel and type: the cursor is in the question field, and nothing under the pointer moves. The windows here are never shown.
@MainActor
final class PanelCursorTests: ShortcutAppCase {
    private func views<Kind: NSView>(_ kind: Kind.Type, in view: NSView?) -> [Kind] {
        guard let view else { return [] }
        return [view as? Kind].compactMap { $0 } + view.subviews.flatMap { views(kind, in: $0) }
    }

    private func field(_ hint: String, in window: NSWindow) throws -> NSTextField {
        try XCTUnwrap(views(NSTextField.self, in: window.contentView).first { $0.accessibilityLabel() == hint }, hint)
    }

    private func question(in window: NSWindow) throws -> NSTextField { try field("Type a question", in: window) }

    private func type(_ text: String, in window: NSWindow) throws {
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView, "nobody takes the typing")
        editor.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        settle(window)
    }

    // MARK: - The cursor

    func testTypingWorksAtOnce() async throws {
        let app = try app()
        app.typed.callCursor()  // the panel opens for the first time, and its field is not made yet
        let window = panel(app)
        XCTAssertNotNil(try question(in: window).currentEditor())
        try type("where is it", in: window)
        XCTAssertEqual(app.typed.text, "where is it")
        await app.shutdown()
    }

    /// The panel keeps the field that was used last, and that can be the one for the key.
    func testItIsTheQuestionFieldAndNotTheOneForTheKey() async throws {
        let app = try app(key: nil)
        await app.connector.finishKeyCheck()
        let window = panel(app)
        let key = try field("Anthropic API key", in: window)
        app.typed.callCursor()
        settle(window)
        XCTAssertNil(key.currentEditor(), "The question field is off until there is a key, and then nothing has the cursor")
        window.makeFirstResponder(key)
        try type("sk-ant-new", in: window)
        let isSaved = await app.checkAndSaveKey("sk-ant-new")
        XCTAssertTrue(isSaved)
        try await rest(window)
        XCTAssertTrue(app.canAsk)
        XCTAssertNotNil(try question(in: window).currentEditor(), "Now it can be typed in")
        await app.shutdown()
    }

    func testTheCursorIsNotTakenFromSomebodyWhoTypes() async throws {
        let app = try app(key: nil)
        await app.connector.finishKeyCheck()
        let window = panel(app)
        app.typed.callCursor()
        settle(window)
        let key = try field("Anthropic API key", in: window)
        window.makeFirstResponder(key)
        try type("sk-ant-ne", in: window)
        app.use(.plan)
        app.use(.apiKey)
        app.model = .haiku
        try await rest(window)
        XCTAssertNil(try question(in: window).currentEditor())
        await app.shutdown()
    }

    /// Typing goes on where it stopped, and replaces nothing.
    func testHalfAQuestionIsGoneOnWith() async throws {
        let app = try app()
        app.typed.text = "where is"
        let window = panel(app)
        app.typed.callCursor()
        settle(window)
        try type(" the button", in: window)
        XCTAssertEqual(app.typed.text, "where is the button")
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.setSelectedRange(NSRange(location: 5, length: 3))
        app.typed.callCursor()
        settle(window)
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 5, length: 3), "The cursor is there already, and stays where it is")
        await app.shutdown()
    }

    func testTheNextOpeningCallsItAgain() async throws {
        let app = try app()
        let window = panel(app)
        app.typed.callCursor()
        settle(window)
        window.makeFirstResponder(nil)
        settle(window)
        XCTAssertNil(try question(in: window).currentEditor())
        app.typed.callCursor()
        settle(window)
        XCTAssertNotNil(try question(in: window).currentEditor())
        await app.shutdown()
    }

    /// What is prepared after the launch leaves no trace, and does not get in the way of whoever is quicker.
    func testWarmingUpChangesNothing() async throws {
        let app = try app()
        PanelView.warmUp(for: app)
        XCTAssertEqual(app.typed.calls, 0)
        XCTAssertEqual(app.phase, .idle)
        XCTAssertFalse(app.isPanelOpen)
        XCTAssertFalse(app.isShowingMore)
        app.isPanelOpen = true
        app.clickMicrophone()
        PanelView.warmUp(for: app)
        XCTAssertTrue(app.isTalking)
        app.isPanelOpen = false
        await app.shutdown()
    }

    // MARK: - While somebody talks

    func testReturnInTheFieldEndsATalk() async throws {
        let app = try app()
        app.isPanelOpen = true
        app.typed.text = "half"
        let window = panel(app)
        app.clickMicrophone()
        settle(window)
        try await Task.sleep(for: .milliseconds(500))
        let editor = try XCTUnwrap(try question(in: window).currentEditor() as? NSTextView)
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(app.phase, .thinking)
        XCTAssertEqual(app.typed.text, "half")
        try await eventually("it was answered") { app.phase == .idle }
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
    }

    /// The second click has to hit the microphone, too, whatever the line above said before.
    func testTheMicrophoneStaysUnderThePointer() async throws {
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        func microphone() throws -> CGRect {
            settle(window)
            let button = try XCTUnwrap(views(TalkButton.Catcher.self, in: window.contentView).first)
            let frame = button.convert(button.bounds, to: nil)
            return CGRect(x: frame.minX, y: (window.contentView?.bounds.height ?? 0) - frame.maxY, width: frame.width, height: frame.height)
        }
        let long = "Claude did not answer, because the connection was lost in the middle of it. Look at your network, and then ask the same question again."
        let place = try microphone()
        for before in [nil, "Done.", "This is a sentence that needs two lines in the panel.", long] {
            app.phase = before == long ? .failed(long) : .idle
            app.notice = before == long ? nil : before
            XCTAssertEqual(try microphone(), place, before ?? "nothing")
            app.clickMicrophone()
            XCTAssertTrue(app.isTalking)
            XCTAssertEqual(try microphone(), place, before ?? "nothing")
            app.dropTalk()
        }
        for isShowingMore in [true, false] {
            app.isShowingMore = isShowingMore
            XCTAssertEqual(try microphone(), place, "With More open and closed")
        }
        app.isPanelOpen = false
        await app.shutdown()
    }

    private func click(at time: Double, in window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: time, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1
        ))
    }

    /// Some people always click twice. The question that has just gone out must not be stopped by that.
    func testADoubleClickAlsoAsksOnce() async throws {
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        let button = try XCTUnwrap(views(TalkButton.Catcher.self, in: window.contentView).first)
        for time in [10, 10.15] { button.mouseDown(with: try click(at: time, in: window)) }
        XCTAssertTrue(app.isTalking)
        try await Task.sleep(for: .milliseconds(600))
        for time in [13, 13.15] { button.mouseDown(with: try click(at: time, in: window)) }
        XCTAssertEqual(app.phase, .thinking)
        try await eventually("it was answered") { app.lastReply == "From the API." && app.phase == .idle }
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(ears.microphones.count, 1)
        app.isPanelOpen = false
        await app.shutdown()
    }

    func testTheMicrophoneTakesTheFirstClickAndNoneWhileItIsOff() async throws {
        for (key, isOn) in [("sk-ant-test", true), (nil, false)] as [(String?, Bool)] {
            let app = try app(key: key)
            await app.connector.finishKeyCheck()
            app.isPanelOpen = true
            let window = panel(app)
            let button = try XCTUnwrap(views(TalkButton.Catcher.self, in: window.contentView).first)
            XCTAssertTrue(button.acceptsFirstMouse(for: nil), "The panel may have lost the keyboard to another app")
            button.mouseDown(with: try click(at: 10, in: window))
            XCTAssertEqual(app.isTalking, isOn)
            app.isPanelOpen = false
            await app.shutdown()
        }
    }

    /// VoiceOver uses the same keys as the shortcut, so this is the way to talk with it.
    func testVoiceOverFindsTheMicrophone() async throws {
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        XCTAssertTrue(texts(in: window).contains("Talk"))
        app.clickMicrophone()
        XCTAssertTrue(texts(in: window).contains("Ask what you said"))
        app.isPanelOpen = false
        await app.shutdown()
    }
}
