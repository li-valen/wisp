import CoreGraphics
import XCTest
@testable import WispCore

final class ChordStateTests: XCTestCase {
    private let control = CGEventFlags.maskControl
    private let option = CGEventFlags.maskAlternate
    private let command = CGEventFlags.maskCommand
    private let shift = CGEventFlags.maskShift
    private var chord: CGEventFlags { [control, option] }

    /// Feeds in modifier states, each with the number of keys pressed so far, and returns the changes.
    private func changes(_ steps: [(CGEventFlags, UInt32)]) -> [ChordState.Change?] {
        var state = ChordState()
        return steps.map { flags, keyPresses in
            let (next, change) = state.updated(with: flags, keyPresses: keyPresses)
            state = next
            return change
        }
    }

    func testHoldingBothKeysAndLettingGoIsAQuestion() {
        XCTAssertEqual(changes([(control, 7), (chord, 7), (control, 7), ([], 7)]), [nil, .pressed, .released, nil])
        XCTAssertEqual(changes([(chord, 0), ([], 0)]), [.pressed, .released])
    }

    func testCapsLockAndFnDoNotMatter() {
        XCTAssertEqual(changes([([.maskAlphaShift, control, option], 0), ([.maskSecondaryFn, control, option], 0)]), [.pressed, nil])
    }

    func testAnotherKeyMakesItAShortcutForAnotherApp() {
        // Control+Option+Left, noticed at release.
        XCTAssertEqual(changes([(control, 3), (chord, 3), (option, 4), ([], 4)]), [nil, .pressed, .interrupted, nil])
        // The same, noticed by a check while the keys are still down.
        XCTAssertEqual(changes([(chord, 3), (chord, 3), (chord, 4), (control, 4)]), [.pressed, nil, .interrupted, nil])
    }

    func testKeyCountMayWrapAround() {
        XCTAssertEqual(changes([(chord, .max), (chord, 0)]), [.pressed, .interrupted])
    }

    func testAddingCommandOrShiftMakesItAShortcutForAnotherApp() {
        XCTAssertEqual(changes([(chord, 0), ([control, option, shift], 0), (chord, 0), (option, 0)]), [.pressed, .interrupted, nil, nil])
        XCTAssertEqual(changes([(chord, 0), ([control, option, command], 0)]), [.pressed, .interrupted])
    }

    func testRepeatedShortcutsWithControlHeldAreEachInterrupted() {
        XCTAssertEqual(
            changes([(control, 0), (chord, 0), (chord, 1), (control, 1), (chord, 1), (chord, 2), ([], 2)]),
            [nil, .pressed, .interrupted, nil, .pressed, .interrupted, nil]
        )
    }

    func testOtherShortcutsNeverStartListening() {
        XCTAssertEqual(changes([(command, 0), ([command, control], 0), ([command, control, option], 0), (chord, 0)]), [nil, nil, nil, nil])
        XCTAssertEqual(changes([([control, shift], 0), ([control, shift, option], 0), (chord, 0), ([], 0)]), [nil, nil, nil, nil])
    }

    func testAfterAnInterruptionTheNextHoldIsAQuestionAgain() {
        XCTAssertEqual(
            changes([(chord, 0), (chord, 1), ([], 1), (control, 1), (chord, 1), ([], 1)]),
            [.pressed, .interrupted, nil, nil, .pressed, .released]
        )
    }

    func testEveryPressEndsExactlyOnce() {
        var generator = SystemRandomNumberGenerator()
        var state = ChordState()
        var keyPresses: UInt32 = 0
        var isOpen = false
        for _ in 0..<5_000 {
            let flags = [control, option, command, shift]
                .filter { _ in Bool.random(using: &generator) }
                .reduce(CGEventFlags()) { $0.union($1) }
            keyPresses += Int.random(in: 0..<4, using: &generator) == 0 ? 1 : 0
            let (next, change) = state.updated(with: flags, keyPresses: keyPresses)
            state = next
            switch change {
            case .pressed: XCTAssertFalse(isOpen); isOpen = true
            case .released, .interrupted: XCTAssertTrue(isOpen); isOpen = false
            case nil: break
            }
            XCTAssertEqual(state.isPressed, isOpen)
        }
    }
}
