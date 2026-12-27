import CoreGraphics
import XCTest
@testable import WispCore

final class ShortcutRecorderTests: XCTestCase {
    private typealias Event = ShortcutRecorder.Event

    private let control = ModifierKey.control.flags(on: .left)
    private let option = ModifierKey.option.flags(on: .left)
    private let rightOption = ModifierKey.option.flags(on: .right)
    private let command = ModifierKey.command.flags(on: .left)
    private let fn = ModifierKey.function.flags(on: .left)
    private let space = OrdinaryKey(code: 49, typed: " ")
    private let f5 = OrdinaryKey(code: 96, typed: "")
    private let escape = OrdinaryKey(code: 53, typed: "\u{1B}")

    /// Feeds in events, and returns what came out of each one and what the row showed after it.
    private func run(_ events: [Event], taken: Set<KeyStroke> = []) -> (outcomes: [ShortcutRecorder.Outcome?], shown: [String]) {
        var recorder = ShortcutRecorder(takenByMac: taken)
        var (outcomes, shown) = ([ShortcutRecorder.Outcome?](), [String]())
        for event in events {
            let (next, outcome) = recorder.updated(with: event)
            recorder = next
            outcomes.append(outcome)
            shown.append(next.held.caps.map(\.text).joined(separator: "+"))
        }
        return (outcomes, shown)
    }

    private func made(_ shortcut: TalkShortcut) -> ShortcutRecorder.Outcome { .chosen(shortcut) }

    func testLettingGoSetsTheKeysThatWereDownTogether() {
        let result = run([.modifiers(control), .modifiers([control, option]), .modifiers(option), .modifiers([])])
        XCTAssertEqual(result.outcomes, [nil, nil, nil, made(.standard)])
        XCTAssertEqual(result.shown, ["Left Control", "Control+Option", "Left Option", ""], "The row shows what is down now")
    }

    func testOneKeyAloneIsSetByLettingGo() {
        let result = run([.modifiers(rightOption), .modifiers([])])
        XCTAssertEqual(result.outcomes, [nil, made(.rightOption)])
        XCTAssertEqual(result.shown, ["Right Option", ""])
        XCTAssertEqual(run([.modifiers(fn), .modifiers([])]).outcomes, [nil, made(.globe)])
    }

    func testAnOrdinaryKeyWithAModifier() throws {
        let wanted = try TalkShortcut.checked(HeldKeys(flags: control, key: space), takenByMac: []).get()
        let keys: [Event] = [.modifiers(control), .keyDown(space, control), .keyUp(49), .modifiers([])]
        XCTAssertEqual(run(keys).outcomes, [nil, nil, nil, made(wanted)])
        XCTAssertEqual(run(keys).shown, ["Left Control", "Control+Space", "Left Control", ""])
        // With Command down, macOS does not always report that the key went up.
        XCTAssertEqual(run([.modifiers(control), .keyDown(space, control), .modifiers([])]).outcomes, [nil, nil, made(wanted)])
    }

    func testAFunctionKeyAlone() throws {
        let wanted = try TalkShortcut.checked(HeldKeys(flags: [], key: f5), takenByMac: []).get()
        XCTAssertEqual(run([.keyDown(f5, fn), .keyUp(96)]).outcomes, [nil, made(wanted)], "macOS marks it with Fn")
        XCTAssertEqual(run([.keyDown(f5, fn), .keyUp(96)]).shown, ["F5", ""])
        XCTAssertEqual(run([.modifiers(fn), .keyDown(f5, fn), .keyUp(96), .modifiers([])]).outcomes, [nil, nil, nil, made(wanted)])
    }

    func testEscCancelsButNotTogetherWithAModifier() {
        XCTAssertEqual(run([.keyDown(escape, [])]).outcomes, [.cancelled])
        let quit = run([.modifiers(command), .modifiers([command, option]), .keyDown(escape, [command, option]), .modifiers([])])
        XCTAssertEqual(quit.outcomes, [nil, nil, nil, .refused(.usedByMac("Option, Command and Esc"))])
    }

    func testARefusalLeavesTheRecorderReadyForTheNextTry() {
        let result = run([.modifiers(option), .modifiers([]), .modifiers(rightOption), .modifiers([])])
        XCTAssertEqual(result.outcomes, [nil, .refused(.leftAlone(.option)), nil, made(.rightOption)])
    }

    func testCapsLockIsRefusedAtOnce() {
        XCTAssertEqual(run([.capsLock]).outcomes, [.refused(.capsLock)])
        XCTAssertEqual(run([.modifiers([.maskAlphaShift])]).outcomes, [nil], "Caps Lock may simply be on")
        XCTAssertEqual(run([.modifiers([rightOption, .maskAlphaShift]), .modifiers(.maskAlphaShift)]).outcomes, [nil, made(.rightOption)])
    }

    func testKeysThatMacOSUsesAreRefused() {
        let taken: Set = [KeyStroke(code: 49, modifiers: [.command])]
        XCTAssertEqual(
            run([.modifiers(command), .keyDown(space, command), .keyUp(49), .modifiers([])], taken: taken).outcomes.last,
            .refused(.usedByMac("Command and Space"))
        )
    }

    func testAKeyThatWasDownBeforeRecordingBeganDoesNotCount() {
        XCTAssertEqual(run([.keyUp(36), .modifiers([])]).outcomes, [nil, nil])
    }
}
