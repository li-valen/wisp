import Carbon.HIToolbox
import WispCore
import XCTest
@testable import Wisp

/// What the keys do, for every kind of shortcut.
@MainActor
final class HotkeyTests: XCTestCase {
    private typealias Move = FakeKeyboard.Move
    private enum Report: Equatable { case press, release, interrupt, tap }

    private var reports: [Report] = []

    private func hotkey(_ shortcut: TalkShortcut, _ fake: FakeKeyboard) -> Hotkey {
        reports = []
        let hotkey = Hotkey(shortcut, keyboard: fake.keyboard)
        hotkey.onPress = { [weak self] in self?.reports.append(.press) }
        hotkey.onRelease = { [weak self] in self?.reports.append(.release) }
        hotkey.onInterrupt = { [weak self] in self?.reports.append(.interrupt) }
        hotkey.onTap = { [weak self] _ in self?.reports.append(.tap) }
        XCTAssertTrue(hotkey.start())
        return hotkey
    }

    func testEveryKindOfShortcutGivesOnePressAndOneEnd() {
        let table: [(TalkShortcut, [Move], [Report])] = [
            (.standard, [.hold(.control), .hold([.control, .option]), .wait(900), .hold(.option), .hold([])], [.press, .release]),
            (.standard, [.hold([.control, .option]), .wait(90), .type, .wait(200), .hold([])], [.press, .interrupt]),
            (.standard, [.hold([.control, .option]), .hold([.control, .option, .command]), .hold([])], [.press, .interrupt]),
            (.rightOption, [.hold(.rightOption), .wait(180), .wait(900), .hold([])], [.press, .release]),
            (.rightOption, [.hold(.rightOption), .wait(200), .type, .wait(200), .hold([])], [.press, .interrupt]),
            (.globe, [.hold(.fn), .wait(180), .wait(900), .hold([])], [.press, .release]),
            (.globe, [.hold(.fn), .wait(180), .hold([.fn, .control]), .hold([])], [.press, .interrupt]),
            (.commandShift, [.hold(.command), .hold([.command, .shift]), .wait(900), .hold([])], [.press, .release]),
            (.commandShift, [.hold([.command, .shift]), .type, .hold(.command), .hold([])], [.press, .interrupt]),
            (.f5, [.keyDown, .wait(900), .keyUp], [.press, .release]),
            (.controlSpace, [.hold(.control), .keyDown, .wait(900), .keyUp, .hold([])], [.press, .release]),
            (.controlSpace, [.hold(.control), .keyDown, .hold([]), .wait(200), .keyUp], [.press, .release]),
        ]
        for (shortcut, moves, expected) in table {
            let fake = FakeKeyboard()
            fake.play(moves, on: hotkey(shortcut, fake))
            XCTAssertEqual(reports, expected, "\(shortcut.name): \(moves)")
        }
    }

    /// Whoever holds the keys to stop Wisp in the middle of a text wants to say something.
    func testWhatWispTypesIsNoOtherKey() {
        let shortcuts: [(TalkShortcut, CGEventFlags)] = [(.standard, [.control, .option]), (.rightOption, .rightOption)]
        for (shortcut, keys) in shortcuts {
            let fake = FakeKeyboard()
            let moves: [Move] = [.typedByApp, .hold(keys), .typedByApp, .wait(90), .typedByApp, .wait(90), .wait(900), .hold([])]
            fake.play(moves, on: hotkey(shortcut, fake))
            XCTAssertEqual(reports, [.press, .release], shortcut.name)
        }
    }

    // MARK: A single modifier

    func testTypingWithRightOptionDoesNothingAtAll() {
        let fake = FakeKeyboard()
        fake.play([.hold(.rightOption), .wait(120), .type, .wait(60), .wait(400), .hold([])], on: hotkey(.rightOption, fake))
        XCTAssertEqual(reports, [])
        fake.play([.hold(.option), .wait(180), .wait(900), .hold([])], on: hotkey(.rightOption, fake))
        XCTAssertEqual(reports, [], "The left one is for typing")
    }

    func testAHeldRightOptionCountsWithoutAnyNews() async throws {
        let fake = FakeKeyboard()
        var keyboard = fake.keyboard
        keyboard.now = { .now }
        let hotkey = Hotkey(.rightOption, keyboard: keyboard)
        var pressedAt: ContinuousClock.Instant?
        hotkey.onPress = { pressedAt = .now }
        XCTAssertTrue(hotkey.start())
        let start = ContinuousClock.now
        fake.play([.hold(.rightOption)], on: hotkey)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertNil(pressedAt)
        try await Task.sleep(for: .milliseconds(400))
        let waited = start.duration(to: try XCTUnwrap(pressedAt))
        XCTAssertGreaterThanOrEqual(waited, .milliseconds(180))
        hotkey.stop()
    }

    func testABriefTapIsReportedAsATapOnly() {
        let fake = FakeKeyboard()
        fake.play([.hold(.rightOption), .wait(80), .hold([]), .wait(90)], on: hotkey(.rightOption, fake))
        XCTAssertEqual(reports, [.tap])
    }

    // MARK: The mouse

    func testClicksAndDragsWithTheKeysDownAreNoQuestion() {
        let rightCommand = ModifierKey.command.flags(on: .right)
        let click: [Move] = [.hold(rightCommand), .wait(60), .click, .wait(40), .hold([]), .wait(100)]
        let table: [(TalkShortcut, [Move], [Report])] = [
            (.rightOption, [.hold(.rightOption), .wait(90), .click, .wait(90), .click, .wait(900), .hold([])], []),
            (.rightOption, [.hold(.rightOption), .wait(180), .wait(400), .click, .wait(200), .hold([])], [.press, .interrupt]),
            (.commandShift, [.hold([.command, .shift]), .wait(50), .click, .hold([])], [.press, .interrupt]),
            (.rightCommand, click + click, []),
            (.rightCommand, [.click, .hold(rightCommand), .wait(180), .wait(400), .hold([])], [.press, .release]),
        ]
        for (shortcut, moves, expected) in table {
            let fake = FakeKeyboard()
            fake.play(moves, on: hotkey(shortcut, fake))
            XCTAssertEqual(reports, expected, "\(shortcut.name): \(moves)")
        }
    }

    func testAClickInTheMiddleOfAQuestionDoesNotEndItWhereItMeansNothing() {
        let table: [(TalkShortcut, [Move])] = [
            (.standard, [.hold([.control, .option]), .wait(400), .click, .wait(400), .hold([])]),
            (.globe, [.hold(.fn), .wait(180), .click, .wait(400), .hold([])]), (.f5, [.keyDown, .wait(400), .click, .wait(400), .keyUp]),
        ]
        for (shortcut, moves) in table {
            let fake = FakeKeyboard()
            fake.play(moves, on: hotkey(shortcut, fake))
            XCTAssertEqual(reports, [.press, .release], shortcut.name)
        }
    }

    // MARK: An ordinary key

    func testFnBeforeF5IsOnlyPartOfTheName() {
        let fake = FakeKeyboard()
        fake.play([.keyDown, .wait(900), .keyUp], on: hotkey(.fnF5, fake))
        XCTAssertEqual(reports, [.press, .release])
        XCTAssertEqual(fake.registered, [KeyStroke(code: 96, modifiers: [])])
        XCTAssertFalse(fake.isTapRunning)
    }

    func testRepeatsOfTheKeyDoNotInterruptItsOwnHold() {
        let fake = FakeKeyboard()
        fake.play([.keyDown, .keyDown, .wait(200), .keyDown, .type, .wait(200), .keyDown, .keyUp], on: hotkey(.f5, fake))
        XCTAssertEqual(reports, [.press, .release])
    }

    func testALostReleaseEndsTheHoldOnceTheSystemSaysSo() {
        let fake = FakeKeyboard()
        let hotkey = hotkey(.f5, fake)
        fake.play([.keyDown, .wait(200)], on: hotkey)
        fake.isKeyDown = false
        fake.play([.wait(200), .wait(200), .keyUp], on: hotkey)
        XCTAssertEqual(reports, [.press, .release])
    }

    func testASystemThatNeverSeesTheKeyDoesNotEndTheHold() {
        let fake = FakeKeyboard()
        let hotkey = hotkey(.f5, fake)
        fake.play([.keyDown], on: hotkey)
        fake.isKeyDown = false
        fake.play([.wait(200), .wait(200)], on: hotkey)
        XCTAssertEqual(reports, [.press])
    }

    func testAKeyThatWasGivenBackIsNotHeardAnyMore() {
        let fake = FakeKeyboard()
        let hotkey = hotkey(.f5, fake)
        hotkey.stop()
        fake.play([.keyDown, .keyUp], on: hotkey)
        XCTAssertEqual(reports, [])
        XCTAssertEqual(fake.givenBack, 1)
    }

    // MARK: Changing and stopping

    func testChangingTheKeysDuringAHoldEndsItWithOneInterrupt() {
        for (shortcut, hold) in [(TalkShortcut.standard, Move.hold([.control, .option])), (.f5, .keyDown)] {
            let fake = FakeKeyboard()
            let hotkey = hotkey(shortcut, fake)
            fake.play([hold, .wait(400)], on: hotkey)
            hotkey.use(.rightOption)
            XCTAssertTrue(hotkey.start())
            fake.play([.keyUp, .hold([]), .wait(200)], on: hotkey)
            XCTAssertEqual(reports, [.press, .interrupt])
            fake.play([.hold(.rightOption), .wait(180), .hold([])], on: hotkey)
            XCTAssertEqual(reports, [.press, .interrupt, .press, .release], "The new keys work at once")
        }
    }

    func testATapThatMacOSEndedDuringAHoldInterruptsItAndStartsAgain() {
        let fake = FakeKeyboard()
        let hotkey = hotkey(.standard, fake)
        fake.play([.hold([.control, .option])], on: hotkey)
        fake.tap?.stop()
        XCTAssertTrue(hotkey.start())
        XCTAssertEqual(reports, [.press, .interrupt])
        XCTAssertEqual(fake.tapsStarted, 2)
    }

    func testStartingAgainChangesNothing() {
        let fake = FakeKeyboard()
        let hotkey = hotkey(.controlSpace, fake)
        fake.play([.hold(.control), .keyDown], on: hotkey)
        XCTAssertTrue(hotkey.start())
        XCTAssertEqual(reports, [.press])
        XCTAssertEqual(fake.registered, [KeyStroke(code: 49, modifiers: [.control])])
        XCTAssertFalse(fake.isTapRunning, "A registered key needs no tap")
    }

    // MARK: Carbon, without registering anything

    func testEachHandlerKnowsItsOwnKey() throws {
        for number in [HotKeyNumber.escape, .shortcut] { XCTAssertEqual(HotKeyNumber.of(try event(about: number.id)), number) }
        XCTAssertNil(HotKeyNumber.of(try event(about: EventHotKeyID(signature: 1, id: 2))), "Another app's key")
        XCTAssertNil(HotKeyNumber.of(try event(about: nil)))
    }

    private func event(about id: EventHotKeyID?) throws -> EventRef {
        var made: EventRef?
        XCTAssertEqual(CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &made), noErr)
        let event = try XCTUnwrap(made)
        if var id {
            let size = MemoryLayout<EventHotKeyID>.size
            SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), size, &id)
        }
        return event
    }

    func testTheListOfMacOSIsReadCorrectly() {
        func entry(_ code: Int, _ modifiers: Int, _ isOn: Bool = true) -> [String: Any] {
            [kHISymbolicHotKeyCode as String: code, kHISymbolicHotKeyModifiers as String: modifiers, kHISymbolicHotKeyEnabled as String: isOn]
        }
        XCTAssertEqual(SystemShortcuts.stroke(from: entry(49, cmdKey)), KeyStroke(code: 49, modifiers: [.command]))
        XCTAssertEqual(SystemShortcuts.stroke(from: entry(103, 0x20000)), KeyStroke(code: 103, modifiers: []), "F11 comes with Fn")
        XCTAssertEqual(SystemShortcuts.stroke(from: entry(14, 0x20000)), KeyStroke(code: 14, modifiers: [.function]))
        XCTAssertNil(SystemShortcuts.stroke(from: entry(49, controlKey, false)), "It is switched off")
        XCTAssertNil(SystemShortcuts.stroke(from: entry(65535, 0)))
    }

    func testTheGlobeKeyIsBusyUntilItIsSetToDoNothing() {
        XCTAssertTrue(Keyboard.isGlobeKeyBusy(setting: nil))
        XCTAssertTrue(Keyboard.isGlobeKeyBusy(setting: 2))
        XCTAssertFalse(Keyboard.isGlobeKeyBusy(setting: 0))
    }
}
