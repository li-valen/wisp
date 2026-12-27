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
    ///
    /// - Parameters:
    ///   - lost: Before which events a key is pressed that macOS or another app takes. Only the system's count tells of it.
    ///   - count: The system's count at the start.
    private func run(
        _ events: [Event], taken: Set<KeyStroke> = [], lost: Set<Int> = [], count: UInt32 = 7, countsRepeats: Bool = false
    ) -> (outcomes: [ShortcutRecorder.Outcome?], shown: [String]) {
        var recorder = ShortcutRecorder(takenByMac: taken)
        var (outcomes, shown, count) = ([ShortcutRecorder.Outcome?](), [String](), count)
        for (index, event) in events.enumerated() {
            if lost.contains(index) { count &+= 1 }
            if case .keyDown = event { count &+= 1 }
            if event == .keyRepeat, countsRepeats { count &+= 1 }
            let (next, outcome) = recorder.updated(with: event, keyPresses: count)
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

    func testAFunctionKeyShowsFnOnlyWhenThatWasDown() throws {
        let plain = try TalkShortcut.checked(HeldKeys(flags: [], key: f5), takenByMac: []).get()
        XCTAssertEqual(run([.keyDown(f5, fn), .keyUp(96)]).outcomes, [nil, made(plain)], "macOS marks it with Fn all the same")
        XCTAssertEqual(run([.keyDown(f5, fn), .keyUp(96)]).shown, ["F5", ""])
        let withFn = try TalkShortcut.checked(HeldKeys(flags: fn, key: f5), takenByMac: []).get()
        let built = run([.modifiers(fn), .keyDown(f5, fn), .keyUp(96), .modifiers([])])
        XCTAssertEqual(built.outcomes, [nil, nil, nil, made(withFn)])
        XCTAssertEqual(built.shown, ["Fn", "Fn+F5", "Fn", ""])
        XCTAssertEqual(run([.modifiers(fn), .keyDown(f5, fn), .modifiers([])]).outcomes, [nil, nil, made(withFn)], "Fn went up first")
        XCTAssertEqual(withFn.name, "Fn and F5")
    }

    // MARK: Keys that never arrive

    func testModifiersOfACombinationThatSomebodyElseTakesAreNotChosen() {
        let shift = ModifierKey.shift.flags(on: .left)
        let taken: Set = [KeyStroke(code: 20, modifiers: [.shift, .command])]
        // Command+Shift+3: macOS takes a picture of the screen, and only Command and Shift are heard.
        let picture: [Event] = [.modifiers(command), .modifiers([command, shift]), .modifiers(shift), .modifiers([])]
        XCTAssertEqual(run(picture, taken: taken, lost: [2]).outcomes, [nil, nil, nil, .refused(.usedElsewhere)])
        // Control+Option+Left, with an app that moves windows.
        let window: [Event] = [.modifiers(control), .modifiers([control, option]), .modifiers([])]
        XCTAssertEqual(run(window, lost: [2]).outcomes, [nil, nil, .refused(.usedElsewhere)])
        XCTAssertEqual(run([.modifiers(control), .modifiers([])], lost: [1]).outcomes, [nil, .refused(.usedElsewhere)], "Not: too busy")
        XCTAssertEqual(run([.modifiers(rightOption), .modifiers([])], lost: [1]).outcomes, [nil, .refused(.usedElsewhere)])
        XCTAssertEqual(ShortcutRefusal.usedElsewhere.reason, "macOS or another app already uses that. Try other keys.")
    }

    func testALostKeySpoilsOnlyItsOwnTry() {
        let pair: [Event] = [.modifiers(control), .modifiers([control, option]), .modifiers([])]
        XCTAssertEqual(run(pair + pair, lost: [2]).outcomes, [nil, nil, .refused(.usedElsewhere), nil, nil, made(.standard)])
        XCTAssertEqual(run(pair, lost: [0]).outcomes, [nil, nil, made(.standard)], "It was pressed before this try")
        XCTAssertEqual(run(pair, lost: [2], count: .max).outcomes, [nil, nil, .refused(.usedElsewhere)], "The count starts over")
        XCTAssertEqual(run(pair, count: .max).outcomes, [nil, nil, made(.standard)])
    }

    func testAKeyThatRepeatsIsNotTakenForALostOne() throws {
        let wanted = try TalkShortcut.checked(HeldKeys(flags: control, key: space), takenByMac: []).get()
        let keys: [Event] = [.modifiers(control), .keyDown(space, control), .keyRepeat, .keyRepeat, .keyUp(49), .modifiers([])]
        for countsRepeats in [true, false] {
            XCTAssertEqual(run(keys, countsRepeats: countsRepeats).outcomes, [nil, nil, nil, nil, nil, made(wanted)])
        }
        XCTAssertEqual(run([.keyRepeat, .keyDown(f5, []), .keyUp(96)], countsRepeats: true).shown, ["", "F5", ""], "Down before recording")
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
