import CoreGraphics
import XCTest
@testable import WispCore

final class TalkShortcutTests: XCTestCase {
    private func held(_ modifiers: ModifierKey..., side: ModifierKey.Side = .left, key: OrdinaryKey? = nil) -> HeldKeys {
        HeldKeys(flags: modifiers.map { $0.flags(on: side) }.reduce([]) { $0.union($1) }, key: key)
    }

    private func check(_ keys: HeldKeys, taken: Set<KeyStroke> = []) -> Result<TalkShortcut, ShortcutRefusal> {
        TalkShortcut.checked(keys, takenByMac: taken)
    }

    private let space = OrdinaryKey(code: 49, typed: " ")
    private let j = OrdinaryKey(code: 38, typed: "j")
    private let f5 = OrdinaryKey(code: 96, typed: "\u{F708}")

    // MARK: Names

    func testTheReadyChoicesHaveNamesAndKeyCaps() {
        XCTAssertEqual(TalkShortcut.ready.map(\.name), ["Control and Option", "Right Option", "Fn"])
        XCTAssertEqual(TalkShortcut.standard, TalkShortcut.ready.first)
        XCTAssertEqual(TalkShortcut.standard.caps.map(\.text), ["Control", "Option"])
        XCTAssertEqual(TalkShortcut.rightOption.caps.map(\.text), ["Right Option"])
        XCTAssertEqual(TalkShortcut.standard.caps.map(\.symbol), ["control", "option"])
        XCTAssertEqual(TalkShortcut.globe.caps, [KeyCap(symbol: "globe", text: "Fn")])
    }

    func testNamesReadLikeASentence() throws {
        XCTAssertEqual(try check(held(.command, .shift)).get().name, "Shift and Command")
        XCTAssertEqual(try check(held(.command, .shift, .control, .option)).get().name, "Control, Option, Shift and Command")
        XCTAssertEqual(try check(held(.control, key: space)).get().name, "Control and Space")
        XCTAssertEqual(try check(HeldKeys(flags: [], key: f5)).get().name, "F5")
        XCTAssertEqual(try check(HeldKeys(flags: [], key: f5)).get().caps, [KeyCap(symbol: nil, text: "F5")])
    }

    func testAKeyIsNamedAfterWhatTheKeyboardTypes() {
        XCTAssertEqual(j.name, "J")
        XCTAssertEqual(OrdinaryKey(code: 12, typed: "a").name, "A", "On a French keyboard")
        XCTAssertEqual(OrdinaryKey(code: 123, typed: "\u{F702}").name, "Left Arrow")
        XCTAssertEqual(OrdinaryKey(code: 10, typed: "").name, "Key 10")
        XCTAssertEqual(OrdinaryKey(code: 10, typed: "\u{7}").name, "Key 10")
        XCTAssertEqual(OrdinaryKey(code: 36, typed: "\r").name, "Return")
    }

    // MARK: What can be chosen

    func testTwoToFourModifiersCanBeChosenOnEitherSide() throws {
        for side in [ModifierKey.Side.left, .right] {
            XCTAssertEqual(try check(held(.control, .option, side: side)).get(), .standard)
            XCTAssertNoThrow(try check(held(.function, .command, side: side)).get())
            XCTAssertNoThrow(try check(held(.function, .control, .shift, .command, side: side)).get())
        }
        XCTAssertEqual(check(held(.function, .control, .option, .shift, .command)), .failure(.tooMany))
        XCTAssertEqual(ShortcutRefusal.tooMany.reason, "That is too many. Leave out Fn.")
        XCTAssertNoThrow(try check(held(.control, .option, .shift, .command, key: space)).get(), "The key is not counted")
    }

    func testOneKeyAloneCanBeChosenWhenItIsSeldomUsed() throws {
        XCTAssertEqual(try check(held(.option, side: .right)).get(), .rightOption)
        XCTAssertEqual(try check(held(.command, side: .right)).get().name, "Right Command")
        XCTAssertEqual(try check(held(.control, side: .right)).get().name, "Right Control")
        XCTAssertEqual(try check(held(.function)).get(), .globe)
    }

    func testFunctionKeysNeedNoModifierAndKeepFnInTheirName() throws {
        let plain = try check(HeldKeys(flags: [], key: f5)).get()
        let withFn = try check(held(.function, key: f5)).get()
        XCTAssertEqual(plain.name, "F5")
        XCTAssertEqual(withFn.name, "Fn and F5")
        XCTAssertEqual(withFn.caps, [KeyCap(symbol: "globe", text: "Fn"), KeyCap(symbol: nil, text: "F5")])
        XCTAssertEqual(withFn.stroke, plain.stroke, "macOS marks these keys with Fn whether it is down or not")
        let pageDown = OrdinaryKey(code: 121, typed: "\u{F72D}")
        XCTAssertEqual(try check(held(.function, .control, key: pageDown)).get().name, "Fn, Control and Page Down")
        XCTAssertEqual(check(held(.function, key: pageDown)), .failure(.basic("Page Down")))
        XCTAssertEqual(try check(held(.shift, key: f5)).get().name, "Shift and F5")
        XCTAssertEqual(try check(HeldKeys(flags: [], key: OrdinaryKey(code: 90, typed: ""))).get().name, "F20")
    }

    // MARK: What is refused

    func testArrowsAndDeleteCanBeChosenWithControl() {
        for key in [OrdinaryKey(code: 123, typed: ""), OrdinaryKey(code: 51, typed: ""), OrdinaryKey(code: 36, typed: "")] {
            XCTAssertNoThrow(try check(held(.control, key: key)).get(), key.name)
            XCTAssertNoThrow(try check(held(.option, .command, key: key)).get(), key.name)
        }
        XCTAssertEqual(try check(held(.option, key: OrdinaryKey(code: 14, typed: "e"))).get().name, "Option and E")
    }

    func testEachRefusalHasItsReason() {
        let arrow = OrdinaryKey(code: 123, typed: "\u{F702}")
        let taken: Set = [KeyStroke(code: 49, modifiers: [.command])]
        let cases: [(HeldKeys, String)] = [
            (held(.option), "Left Option is too busy. Try the right one."),
            (held(.command), "Left Command is too busy. Try the right one."),
            (held(.control), "Left Control is too busy. Try the right one."),
            (held(.shift), "Shift is for typing. Add another key."),
            (held(.shift, side: .right), "Shift is for typing. Add another key."),
            (HeldKeys(flags: [], key: j), "J is for typing. Add Control."),
            (HeldKeys(flags: [], key: arrow), "Left Arrow is needed by itself. Add another key."),
            (HeldKeys(flags: [], key: OrdinaryKey(code: 53, typed: "\u{1B}")), "Esc is needed by itself. Add another key."),
            (HeldKeys(flags: [], key: OrdinaryKey(code: 36, typed: "\r")), "Return is needed by itself. Add another key."),
            (HeldKeys(flags: [], key: space), "Space is needed by itself. Add another key."),
            (HeldKeys(flags: [], key: OrdinaryKey(code: 48, typed: "\t")), "Tab is needed by itself. Add another key."),
            (held(.shift, key: j), "Shift with J is for typing. Add Control."),
            (held(.option, key: arrow), "Apps need Option and Left Arrow. Try other keys."),
            (held(.shift, .command, key: arrow), "Apps need Shift, Command and Left Arrow. Try other keys."),
            (held(.shift, key: arrow), "Apps need Shift and Left Arrow. Try other keys."),
            (held(.option, key: OrdinaryKey(code: 51, typed: "\u{7F}")), "Apps need Option and Delete. Try other keys."),
            (held(.command, key: OrdinaryKey(code: 36, typed: "\r")), "Apps need Command and Return. Try other keys."),
            (held(.function, .control, key: j), "Leave out Fn. macOS does not pass it on."),
            (held(.command, key: space), "macOS uses Command and Space itself."),
            (held(.command, key: OrdinaryKey(code: 48, typed: "\t")), "macOS uses Command and Tab itself."),
            (held(.command, .option, key: OrdinaryKey(code: 53, typed: "\u{1B}")), "macOS uses Option, Command and Esc itself."),
            (held(.command, key: OrdinaryKey(code: 8, typed: "c")), "Apps need Command and C. Try other keys."),
        ]
        for (keys, reason) in cases {
            guard case let .failure(refusal) = check(keys, taken: taken) else { XCTFail("not refused: \(reason)"); continue }
            XCTAssertEqual(refusal.reason, reason)
        }
        XCTAssertEqual(ShortcutRefusal.capsLock.reason, "Caps Lock cannot be held. Try another key.")
    }

    func testAKeyThatMacOSUsesOnlyWithOtherModifiersIsFree() throws {
        let taken: Set = [KeyStroke(code: 49, modifiers: [.command])]
        XCTAssertNoThrow(try check(held(.control, key: space), taken: taken).get())
        XCTAssertEqual(check(HeldKeys(flags: [], key: f5), taken: [KeyStroke(code: 96, modifiers: [])]), .failure(.usedByMac("F5")))
    }

    func testBothKeysOfAKindCountAsTheLeftOne() {
        let both = ModifierKey.option.flags(on: .left).union(ModifierKey.option.flags(on: .right))
        XCTAssertEqual(check(HeldKeys(flags: both, key: nil)), .failure(.leftAlone(.option)))
    }

    // MARK: Saving

    func testEveryKindSurvivesSaving() throws {
        let shortcuts = TalkShortcut.ready + [
            try check(held(.command, .shift)).get(), try check(HeldKeys(flags: [], key: f5)).get(), try check(held(.function, key: f5)).get(),
            try check(held(.control, .option, key: space)).get(), try check(held(.control, key: j)).get(),
        ]
        for shortcut in shortcuts {
            let data = try JSONEncoder().encode(shortcut)
            XCTAssertEqual(try JSONDecoder().decode(TalkShortcut.self, from: data), shortcut)
        }
    }

    func testWhatCouldNotBeChosenCannotBeLoadedEither() {
        let bad = [
            #"{"modifiers":[]}"#, #"{"modifiers":["shift"]}"#, #"{"modifiers":["hyper","control"]}"#,
            #"{"modifiers":["control","control"]}"#, #"{"modifiers":[],"key":{"code":38,"label":"J"}}"#,
            #"{"modifiers":["fn","control"],"key":{"code":38,"label":"J"}}"#, #"{"key":{"code":96,"label":"F5"}}"#, "[]", "",
        ]
        for text in bad { XCTAssertThrowsError(try JSONDecoder().decode(TalkShortcut.self, from: Data(text.utf8)), text) }
    }

    func testALongLabelIsNotShown() throws {
        let text = #"{"modifiers":["control"],"key":{"code":38,"label":"Click here to win"}}"#
        XCTAssertEqual(try JSONDecoder().decode(TalkShortcut.self, from: Data(text.utf8)).name, "Control and Key 38")
    }

    // MARK: Clicks

    func testClicksMatterWithKeysThatChangeWhatAClickDoes() throws {
        let command = try check(held(.command, side: .right)).get()
        for shortcut in [TalkShortcut.rightOption, command, try check(held(.command, .shift)).get()] {
            XCTAssertTrue(shortcut.changesClicks, shortcut.name)
        }
        XCTAssertFalse(TalkShortcut.standard.changesClicks)
        XCTAssertFalse(TalkShortcut.globe.changesClicks)
    }

    // MARK: VoiceOver

    func testOnlyControlWithOptionClashesWithVoiceOver() throws {
        XCTAssertTrue(TalkShortcut.standard.clashesWithVoiceOver)
        XCTAssertTrue(try check(held(.control, .option, key: space)).get().clashesWithVoiceOver)
        XCTAssertFalse(TalkShortcut.rightOption.clashesWithVoiceOver)
        XCTAssertFalse(try check(held(.command, .control)).get().clashesWithVoiceOver)
    }
}
