import XCTest
@testable import WispHandsCore

final class KeyChordTests: XCTestCase {
    func testReadsAKeyWithItsModifiersInAnyCaseAndOrder() {
        XCTAssertEqual(KeyChord(parsing: "cmd+s"), KeyChord(.character("s"), .command))
        XCTAssertEqual(KeyChord(parsing: "Shift+CMD+S"), KeyChord(.character("s"), [.command, .shift]))
        XCTAssertEqual(KeyChord(parsing: "return"), KeyChord(.named(.enter)))
        XCTAssertEqual(KeyChord(parsing: "ctrl+opt+left"), KeyChord(.named(.left), [.control, .option]))
    }

    func testReadsTheOtherNamesClaudeUses() {
        XCTAssertEqual(KeyChord(parsing: "super+Page_Down"), KeyChord(.named(.pageDown), .command))
        XCTAssertEqual(KeyChord(parsing: "BackSpace"), KeyChord(.named(.delete)))
        XCTAssertEqual(KeyChord(parsing: "enter"), KeyChord(parsing: "Return"))
        XCTAssertEqual(KeyChord(parsing: "cmd+comma"), KeyChord(.character(","), .command))
    }

    func testThePlusKeyCanBePressedToo() {
        let zoomIn = KeyChord(.character("+"), .command)
        XCTAssertEqual(KeyChord(parsing: "cmd++"), zoomIn)
        XCTAssertEqual(KeyChord(parsing: "cmd+plus"), zoomIn)
        XCTAssertEqual(KeyChord(parsing: "+"), KeyChord(.character("+")))
    }

    func testRefusesUnknownKeysAndModifiersAlone() {
        for text in ["", " ", "cmd", "cmd+", "+s", "cmd+shift", "cmd+foo", "foo+s", "s+cmd", "cmd s", "\n"] {
            XCTAssertNil(KeyChord(parsing: text), text)
        }
    }

    func testEveryNamedKeyHasItsOwnCodeAndCanBeRead() {
        XCTAssertEqual(Set(NamedKey.allCases.map(\.code)).count, NamedKey.allCases.count)
        for key in NamedKey.allCases {
            XCTAssertEqual(KeyChord(parsing: key.rawValue), KeyChord(.named(key)))
        }
        XCTAssertTrue(NamedKey.otherNames.keys.allSatisfy { NamedKey(rawValue: $0) == nil })
    }

    /// Locking, logging out and Force Quit act on the whole Mac, also when they are sent to one app. The others never reach an app.
    func testShortcutsThatOnlyMacOSGetsAreNeverSent() throws {
        let refused = [
            "ctrl+cmd+q", "cmd+shift+q", "cmd+option+shift+q", "cmd+option+esc", "cmd+option+shift+esc", "cmd+space", "cmd+tab",
            "cmd+shift+tab", "cmd+shift+3", "cmd+shift+4", "cmd+shift+5", "ctrl+cmd+shift+4", "fn+cmd+space",
        ]
        for name in refused { XCTAssertTrue(try XCTUnwrap(KeyChord(parsing: name)).isForMacOSOnly, name) }
        for name in ["cmd+q", "cmd+shift+p", "ctrl+tab", "tab", "space", "cmd+3", "esc", "shift+tab", "cmd+option+left"] {
            XCTAssertFalse(try XCTUnwrap(KeyChord(parsing: name)).isForMacOSOnly, name)
        }
    }

    func testModifiersCarryTheSystemsFlags() {
        XCTAssertEqual(KeyModifiers([.command, .shift]).eventFlags, [.maskCommand, .maskShift])
    }
}
