import Carbon.HIToolbox
import WispHandsCore
import XCTest
@testable import WispHands

/// Reads the layouts that come with macOS, whether they are turned on or not. Changes nothing.
@MainActor
final class KeyboardLayoutTests: XCTestCase {
    private func source(_ id: String) throws -> TISInputSource {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        let found = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource]
        return try XCTUnwrap(found?.first, "macOS has no \(id)")
    }

    private func keys(_ names: String...) throws -> LayoutKeys {
        LayoutKeys(try names.map { try source("com.apple.keylayout.\($0)") })
    }

    func testAShortcutUsesTheKeyThatTypesTheLetter() throws {
        let us = try keys("US"), french = try keys("French"), german = try keys("German")
        XCTAssertEqual(us.withCommand["a"], KeyStroke(code: UInt16(kVK_ANSI_A), modifiers: []))
        XCTAssertEqual(french.withCommand["a"], KeyStroke(code: UInt16(kVK_ANSI_Q), modifiers: []), "cmd+a must not quit the app")
        XCTAssertEqual(german.withCommand["z"], KeyStroke(code: UInt16(kVK_ANSI_Y), modifiers: []))
    }

    func testAKeyThatNeedsShiftSaysSo() throws {
        XCTAssertEqual(try keys("US").withCommand["+"], KeyStroke(code: UInt16(kVK_ANSI_Equal), modifiers: .shift))
        XCTAssertEqual(try keys("German").plain["/"], KeyStroke(code: UInt16(kVK_ANSI_7), modifiers: .shift))
        XCTAssertEqual(try keys("German").plain["+"]?.modifiers, [])
    }

    func testALayoutThatChangesWithCommandIsReadThatWay() throws {
        let dvorak = try keys("DVORAK-QWERTYCMD")
        XCTAssertEqual(dvorak.withCommand["s"]?.code, UInt16(kVK_ANSI_S))
        XCTAssertEqual(dvorak.plain["s"]?.code, UInt16(kVK_ANSI_Semicolon))
    }

    func testShortcutsWorkInALayoutWithoutLatinLetters() throws {
        let russian = try keys("Russian", "ABC")
        XCTAssertEqual(russian.withCommand["s"], KeyStroke(code: UInt16(kVK_ANSI_S), modifiers: []))
        let latin = KeyStroke(code: UInt16(kVK_ANSI_C), modifiers: [], isFromOtherLayout: true)
        XCTAssertEqual(russian.plain["c"], latin, "for ctrl+c")
        XCTAssertEqual(russian.plain["ы"], KeyStroke(code: UInt16(kVK_ANSI_S), modifiers: []))
    }

    func testTheUsersOwnLayoutIsRead() {
        let layout = KeyboardLayout()
        XCTAssertNotNil(layout.stroke(for: "a", with: .command))
        XCTAssertNil(layout.stroke(for: "🍓", with: []))
    }

    func testAnInputMethodIsNotAPlainLayout() throws {
        XCTAssertTrue(InputMethod.isPlainLayout(try source("com.apple.keylayout.French")))
        XCTAssertFalse(InputMethod.isPlainLayout(try source("com.apple.inputmethod.SCIM.ITABC")))
    }
}
