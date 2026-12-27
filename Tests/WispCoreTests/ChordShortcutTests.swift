import CoreGraphics
import XCTest
@testable import WispCore

/// Holds of every shortcut but Control+Option, which `ChordStateTests` covers.
final class ChordShortcutTests: XCTestCase {
    private struct Step {
        let at: Int
        let flags: CGEventFlags
        var keyPresses: UInt32 = 0
    }

    private let start = ContinuousClock.now
    private let left = ModifierKey.option.flags(on: .left)
    private let right = ModifierKey.option.flags(on: .right)
    private let fn = ModifierKey.function.flags(on: .left)

    private func run(_ shortcut: TalkShortcut, _ steps: [Step]) -> (changes: [ChordState.Change?], taps: Int) {
        var state = ChordState(for: shortcut)
        var taps = 0
        let changes = steps.map { step in
            let (next, change) = state.updated(with: step.flags, keyPresses: step.keyPresses, at: start + .milliseconds(step.at))
            state = next
            if next.tap != nil { taps += 1 }
            return change
        }
        return (changes, taps)
    }

    func testARightOptionThatStaysDownCountsAfterTheWait() {
        let result = run(.rightOption, [
            Step(at: 0, flags: right), Step(at: 179, flags: right), Step(at: 180, flags: right), Step(at: 900, flags: right), Step(at: 2000, flags: []),
        ])
        XCTAssertEqual(result.changes, [nil, nil, .pressed, nil, .released])
        XCTAssertEqual(result.taps, 0)
    }

    func testALetterWithinTheWaitIsTyping() {
        let result = run(.rightOption, [
            Step(at: 0, flags: right), Step(at: 180, flags: right, keyPresses: 1), Step(at: 400, flags: right, keyPresses: 1),
            Step(at: 500, flags: [], keyPresses: 1),
        ])
        XCTAssertEqual(result.changes, [nil, nil, nil, nil])
        XCTAssertEqual(result.taps, 0, "Two accented letters in a row must not open the panel")
        let quick = run(.rightOption, [Step(at: 0, flags: right), Step(at: 90, flags: [], keyPresses: 1)])
        XCTAssertEqual(quick.changes, [nil, nil])
        XCTAssertEqual(quick.taps, 0)
    }

    func testAKeyAfterTheWaitInterrupts() {
        let result = run(.rightOption, [Step(at: 0, flags: right), Step(at: 200, flags: right), Step(at: 300, flags: right, keyPresses: 1)])
        XCTAssertEqual(result.changes, [nil, .pressed, .interrupted])
    }

    func testTheLeftOptionNeverCounts() {
        let both = left.union(right)
        XCTAssertEqual(run(.rightOption, [Step(at: 0, flags: left), Step(at: 500, flags: left), Step(at: 600, flags: [])]).changes, [nil, nil, nil])
        XCTAssertEqual(run(.rightOption, [
            Step(at: 0, flags: left), Step(at: 100, flags: both), Step(at: 500, flags: both), Step(at: 600, flags: right), Step(at: 900, flags: right),
        ]).changes, [nil, nil, nil, nil, nil], "Letting go of the left one is not a press of the right one")
        XCTAssertEqual(run(.rightOption, [Step(at: 0, flags: .maskAlternate), Step(at: 300, flags: .maskAlternate)]).changes, [nil, nil])
        XCTAssertEqual(
            run(.rightOption, [Step(at: 0, flags: right), Step(at: 200, flags: right), Step(at: 300, flags: both)]).changes,
            [nil, .pressed, .interrupted]
        )
    }

    func testFlagsWithoutSidesDoNotEndAHold() {
        let result = run(.rightOption, [
            Step(at: 0, flags: right), Step(at: 200, flags: .maskAlternate), Step(at: 400, flags: .maskAlternate), Step(at: 600, flags: []),
        ])
        XCTAssertEqual(result.changes, [nil, .pressed, nil, .released])
    }

    func testAnotherModifierWithinTheWaitBelongsToAnotherShortcut() {
        let more = right.union(ModifierKey.command.flags(on: .left))
        let result = run(.rightOption, [
            Step(at: 0, flags: right), Step(at: 50, flags: more), Step(at: 100, flags: right), Step(at: 400, flags: right), Step(at: 500, flags: []),
        ])
        XCTAssertEqual(result.changes, [nil, nil, nil, nil, nil])
        XCTAssertEqual(result.taps, 0)
    }

    func testAQuickTapIsReportedAsATapAndNotAsAHold() {
        var state = ChordState(for: .globe)
        state = state.updated(with: fn, keyPresses: 4, at: start).state
        XCTAssertNil(state.tap)
        XCTAssertEqual(state.settlesAt, start + .milliseconds(180))
        let (next, change) = state.updated(with: [], keyPresses: 4, at: start + .milliseconds(80))
        XCTAssertNil(change)
        XCTAssertEqual(next.tap, start...(start + .milliseconds(80)))
        XCTAssertNil(next.settlesAt)
        XCTAssertNil(next.updated(with: [], keyPresses: 4, at: start + .milliseconds(90)).state.tap, "It is told once")
    }

    func testFnCountsOnlyWhenItIsPartOfTheShortcut() throws {
        let pair = try TalkShortcut.checked(HeldKeys(flags: fn.union(.maskCommand), key: nil), takenByMac: []).get()
        XCTAssertEqual(run(pair, [Step(at: 0, flags: .maskCommand), Step(at: 9, flags: [.maskCommand, fn]), Step(at: 90, flags: .maskCommand)]).changes, [nil, .pressed, .released])
        XCTAssertEqual(run(.globe, [Step(at: 0, flags: fn), Step(at: 200, flags: fn), Step(at: 300, flags: [])]).changes, [nil, .pressed, .released])
    }

    func testTheWaitCanBeChosen() {
        let state = ChordState(for: .globe, wait: .milliseconds(10)).updated(with: fn, keyPresses: 0, at: start).state
        XCTAssertEqual(state.updated(with: fn, keyPresses: 0, at: start + .milliseconds(10)).change, .pressed)
    }

    func testAShortcutWithAKeyIsNeverHeardAsModifiers() throws {
        let space = try TalkShortcut.checked(HeldKeys(flags: .maskControl, key: OrdinaryKey(code: 49, typed: " ")), takenByMac: []).get()
        XCTAssertEqual(run(space, [Step(at: 0, flags: .maskControl), Step(at: 900, flags: .maskControl), Step(at: 950, flags: [])]).changes, [nil, nil, nil])
    }

    func testEveryPressEndsExactlyOnceWithEveryShortcut() throws {
        let pair = try TalkShortcut.checked(HeldKeys(flags: [.maskCommand, .maskShift], key: nil), takenByMac: []).get()
        for shortcut in TalkShortcut.ready + [pair] {
            var generator = SystemRandomNumberGenerator()
            var state = ChordState(for: shortcut)
            var (keyPresses, time, isOpen, presses) = (UInt32(0), start, false, 0)
            for _ in 0..<5_000 {
                let flags = [left, right, fn, .maskControl, .maskShift, .maskCommand]
                    .filter { _ in Int.random(in: 0..<3, using: &generator) == 0 }
                    .reduce(CGEventFlags()) { $0.union($1) }
                keyPresses += Int.random(in: 0..<6, using: &generator) == 0 ? 1 : 0
                for _ in 0..<2 {
                    time += .milliseconds(Int.random(in: 1..<300, using: &generator))
                    let (next, change) = state.updated(with: flags, keyPresses: keyPresses, at: time)
                    state = next
                    switch change {
                    case .pressed: XCTAssertFalse(isOpen); isOpen = true; presses += 1
                    case .released, .interrupted: XCTAssertTrue(isOpen); isOpen = false
                    case nil: break
                    }
                    XCTAssertEqual(state.isPressed, isOpen)
                }
            }
            XCTAssertGreaterThan(presses, 0, shortcut.name)
        }
    }
}
