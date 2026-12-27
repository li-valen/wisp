import Carbon.HIToolbox
import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// What the panel says about the shortcut, and how it hears new keys.
@MainActor
final class ShortcutPanelTests: ShortcutAppCase {
    private static let noneGranted = PermissionReader(screen: { false }, microphone: { false }, speech: { false }, accessibility: { false })
    private static let typingOnly = PermissionReader(screen: { true }, microphone: { false }, speech: { false }, accessibility: { false })

    // MARK: Texts

    func testEveryTextInThePanelNamesTheChosenKeys() async throws {
        try settings().set(try JSONEncoder().encode(TalkShortcut.rightOption), forKey: ShortcutStore.defaultsKey)
        var all: [String] = []
        for permissions in [PermissionReader.allGranted, Self.typingOnly, Self.noneGranted] {
            for key in ["sk-ant-test", nil] {
                for isAllowed in [true, false] {
                    fake.isListeningAllowed = isAllowed
                    all += try await textsOfEveryStage(try app(permissions: permissions, key: key))
                }
            }
        }
        fake.isListeningAllowed = true
        fake.isVoiceOverOn = true
        all += try await textsOfEveryStage(try app())
        for text in Set(all).sorted() {
            XCTAssertFalse(text.contains("Control"), text)
            XCTAssertFalse(text.localizedCaseInsensitiveContains("both keys"), text)
        }
        for expected in [
            "Hold Right Option, ask about your screen, then let go.", "Tap Right Option twice to open this panel.", "To notice Right Option",
            "Wisp did not hear any words. Keep Right Option down while you talk.", "Listening", "Right Option",
            "Hold the keys you want, then let go. Esc cancels.", "Left Option is too busy. Try the right one.",
        ] { XCTAssertTrue(all.contains(expected), expected) }
    }

    /// At rest, recording, refusing, listening and failed. The ready choices are looked at apart, because they do name other keys.
    private func textsOfEveryStage(_ app: AppState) async throws -> [String] {
        let window = panel(app)
        app.isPanelOpen = true
        var all = texts(in: window)
        app.shortcuts.record()
        all += texts(in: window)
        app.shortcuts.hear(.modifiers(.option))
        app.shortcuts.hear(.modifiers([]))
        all += texts(in: window)
        app.shortcuts.change()
        all += texts(in: window).filter { $0 != TalkShortcut.standard.name }
        app.shortcuts.cancel()
        app.beginListening()
        all += texts(in: window)
        app.cancel()
        app.fail("Wisp did not hear any words. Keep \(app.shortcutName) down while you talk.")
        all += texts(in: window)
        app.isPanelOpen = false
        await app.shutdown()
        return all
    }

    func testThePanelSaysWhyTheShortcutIsOff() async throws {
        fake.isVoiceOverOn = true
        let app = try app()
        let window = panel(app)
        var texts = texts(in: window)
        XCTAssertTrue(texts.contains {
            $0 == "The shortcut is off while VoiceOver is on, because both use Control and Option. Type your question, or change the shortcut."
        })
        XCTAssertTrue(texts.contains("Use Right Option"))
        app.shortcuts.choose(.rightOption)
        texts = self.texts(in: window)
        XCTAssertTrue(texts.contains("Hold Right Option, ask about your screen, then let go."), "It works again, and the panel says so")
        await app.shutdown()

        fake.isVoiceOverOn = false
        fake.kept = [96]
        try settings().set(try JSONEncoder().encode(TalkShortcut.f5), forKey: ShortcutStore.defaultsKey)
        let other = try self.app()
        XCTAssertTrue(self.texts(in: panel(other)).contains("F5 is not available right now. Change the shortcut, or type your question."))
        await other.shutdown()
    }

    func testFnIsNamedWhereItHasToBeHeld() async throws {
        fake.isFnNeededForF1 = true
        let app = try app()
        let window = panel(app)
        app.isPanelOpen = true
        app.shortcuts.record()
        XCTAssertTrue(texts(in: window).contains("Hold the keys you want, then let go. Esc cancels. For F1 to F12, hold Fn too."))
        for keys in [.modifiers(.fn), .keyDown(OrdinaryKey(code: 96, typed: ""), .fn), .keyUp(96), .modifiers([])] as [ShortcutRecorder.Event] {
            app.shortcuts.hear(keys)
        }
        let texts = texts(in: window)
        for expected in [
            "Hold Fn and F5, ask about your screen, then let go.", "Tap Fn and F5 together twice to open this panel.",
            "Other apps do not get it while Wisp runs.",
        ] { XCTAssertTrue(texts.contains(expected), expected) }
        app.isPanelOpen = false
        await app.shutdown()
    }

    func testACapIsNeverNarrowerThanItsName() {
        let caps = TalkShortcut.made([.control, .option, .shift, .command], OrdinaryKey(code: 121, typed: "")).caps
        for hasNames in [true, false] {
            var widths: [CGFloat] = []
            let row = KeyCaps(caps: caps, hasNames: hasNames).onGeometryChange(for: CGFloat.self, of: \.size.width) { widths.append($0) }
            settle(window(row))
            settle(window(row.frame(width: 60)))
            XCTAssertEqual(Set(widths).count, 1, "\(widths)")
        }
    }

    func testAnOrdinaryKeyNeedsNoAccessibility() async throws {
        fake.isListeningAllowed = false
        let app = try app(permissions: PermissionReader(screen: { true }, microphone: { true }, speech: { true }, accessibility: { false }))
        app.permissions.pictureAttempted(isAllowed: true)
        let window = panel(app)
        app.isPanelOpen = true
        XCTAssertTrue(texts(in: window).contains("Allow Accessibility"))
        XCTAssertFalse(app.isShortcutUsable)
        app.shortcuts.choose(.controlSpace)
        XCTAssertTrue(app.isShortcutUsable)
        XCTAssertTrue(app.isSetUp)
        XCTAssertNil(SetupStep.next(permissions: app.permissions, isShortcutBroken: false, connection: app.connection))
        XCTAssertEqual(StatusMark(app), .ready)
        let texts = texts(in: window)
        XCTAssertTrue(texts.contains("Hold Control and Space, ask about your screen, then let go."))
        XCTAssertFalse(texts.contains { $0.contains("Accessibility") || $0.contains("To notice") })
        app.shortcuts.choose(.rightOption)
        XCTAssertFalse(app.isShortcutUsable)
        XCTAssertTrue(self.texts(in: window).contains("To notice Right Option"), "This one does need it")
        app.isPanelOpen = false
        await app.shutdown()
        try settings().set(try JSONEncoder().encode(TalkShortcut.f5), forKey: ShortcutStore.defaultsKey)
        XCTAssertFalse(try self.app().permissions.isAccessibilityNeeded, "Also right after launch")
    }

    func testThePanelLooksAgainWhenTheUserComesBackFromSystemSettings() async throws {
        fake.isGlobeKeyBusy = true
        try settings().set(try JSONEncoder().encode(TalkShortcut.globe), forKey: ShortcutStore.defaultsKey)
        let app = try app()
        let window = panel(app)
        app.isPanelOpen = true
        XCTAssertTrue(texts(in: window).contains("Open Keyboard settings"))
        XCTAssertFalse(app.isWaitingForUser)
        app.shortcuts.openSettings()
        XCTAssertTrue(app.isWaitingForUser)
        fake.isGlobeKeyBusy = false
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
        XCTAssertNil(app.shortcuts.hint)
        XCTAssertFalse(texts(in: window).contains("Open Keyboard settings"))
        app.isPanelOpen = false
        await app.shutdown()
    }

    func testEscBelongsToThePanelWhileKeysAreRecorded() throws {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
        _ = drawings.begin(question: "How?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@board flow \"Steps\"\n@node a \"One\" start\n") + drawings.finish()
        let boards = drawings.boards
        XCTAssertEqual(boards.count, 1)
        func isTaken(isHovering: Bool = false, isRecording: Bool) -> Bool {
            DrawingWindows.needsEscape(for: boards, isHovering: isHovering, isRecording: isRecording)
        }
        XCTAssertTrue(isTaken(isRecording: false))
        XCTAssertFalse(isTaken(isRecording: true))
        XCTAssertFalse(isTaken(isHovering: true, isRecording: true))
        XCTAssertFalse(DrawingWindows.needsEscape(for: [], isHovering: false, isRecording: false))
    }

    func testAResetIsSaidOnce() async throws {
        try settings().set(Data("?".utf8), forKey: ShortcutStore.defaultsKey)
        let notice = "The saved shortcut could not be read. It is Control and Option again."
        let app = try app()
        let window = panel(app)
        app.isPanelOpen = true
        XCTAssertEqual(texts(in: window).filter { $0 == notice }.count, 1)
        app.isPanelOpen = false
        app.isPanelOpen = true
        XCTAssertFalse(texts(in: window).contains(notice))
        app.isPanelOpen = false
        await app.shutdown()
        XCTAssertFalse(try self.app().shortcuts.wasReset)
    }

    // MARK: Keys

    func testKeysFromThePanelAreReadWithTheirSides() throws {
        XCTAssertEqual(KeyCatcher.keys(in: try key(.flagsChanged, 61, .rightOption)), .modifiers(.rightOption))
        XCTAssertEqual(KeyCatcher.keys(in: try key(.flagsChanged, 57, .maskAlphaShift)), .capsLock)
        XCTAssertEqual(KeyCatcher.keys(in: try key(.keyUp, 49)), .keyUp(49))
        XCTAssertEqual(KeyCatcher.keys(in: try key(.keyDown, 49, isRepeat: true)), .keyRepeat)
        guard case let .keyDown(space, flags) = KeyCatcher.keys(in: try key(.keyDown, 49, .control)) else { return XCTFail("no key") }
        XCTAssertEqual(space.name, "Space")
        XCTAssertEqual(flags, .control)
    }

    func testKeysEndInTheFieldAndClicksBesideItEndRecording() throws {
        var (heard, left) = ([ShortcutRecorder.Event](), 0)
        let field = KeyCatcher(onKeys: { heard.append($0) }, onLeave: { left += 1 })
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        field.frame = CGRect(x: 0, y: 100, width: 300, height: 30)
        window.contentView?.addSubview(field)
        XCTAssertTrue(field.isTaken(try key(.keyDown, 38)))
        XCTAssertTrue(field.isTaken(try key(.keyDown, 38, isRepeat: true)), "A repeat is not typed into the question either")
        XCTAssertEqual(heard.count, 2)
        XCTAssertEqual(heard.last, .keyRepeat)
        XCTAssertFalse(field.isTaken(try click(at: CGPoint(x: 280, y: 110), window)))
        XCTAssertEqual(left, 0, "That is the Cancel button")
        XCTAssertFalse(field.isTaken(try click(at: CGPoint(x: 150, y: 20), window)))
        XCTAssertEqual(left, 1)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        XCTAssertEqual(left, 2, "Another window has the keyboard")
        field.removeFromSuperview()
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        XCTAssertEqual(left, 2)
    }

    /// Made here and handed over directly. Nothing is typed.
    private func key(_ type: NSEvent.EventType, _ code: UInt16, _ flags: CGEventFlags = [], isRepeat: Bool = false) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(
            with: type, location: .zero, modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(flags.rawValue)), timestamp: 0, windowNumber: 0,
            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: isRepeat, keyCode: code
        ))
    }

    private func click(at place: CGPoint, _ window: NSWindow) throws -> NSEvent {
        try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown, location: place, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1
        ))
    }
}
