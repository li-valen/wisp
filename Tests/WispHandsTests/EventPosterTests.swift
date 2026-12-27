import Carbon.HIToolbox
import WispHandsCore
import XCTest
@testable import WispHands

/// Makes real events and looks at them. None is posted.
@MainActor
final class EventPosterTests: XCTestCase {
    private func made(_ events: InputEvent...) throws -> [CGEvent] {
        var made: [CGEvent] = []
        let poster = try EventPoster(layout: KeyboardLayout()) { made.append($0) }
        try events.forEach(poster.post)
        return made
    }

    /// Making the real parts is harmless: the first step of a task is what reads, listens and posts.
    func testTheRealPartsCanBeMade() throws {
        let tools = try HandsTools.mac()
        XCTAssertTrue(tools.listing is ElementReader<MacDesktop>)
        XCTAssertTrue(tools.hands is MacHands<MacDesktop>)
    }

    func testEveryEventHasTheTagAndNoModifiersOfTheUser() throws {
        let place = CGPoint(x: 5, y: 6)
        let events = try made(
            .move(to: place), .buttonDown(.right, at: place), .drag(.right, to: place), .buttonUp(.right, at: place), .text("a"),
            .scroll(down: 100, right: -100, at: place), .keyDown(KeyChord(.named(.enter))), .keyUp(KeyChord(.named(.enter)))
        )
        XCTAssertEqual(events.map(\.type), [
            .mouseMoved, .rightMouseDown, .rightMouseDragged, .rightMouseUp, .keyDown, .keyUp, .scrollWheel, .keyDown, .keyUp,
        ])
        for event in events {
            XCTAssertEqual(event.getIntegerValueField(.eventSourceUserData), HandsEventTag.value)
            XCTAssertEqual(event.flags, [])
        }
    }

    func testMouseEventsCarryPlaceButtonAndCount() throws {
        let place = CGPoint(x: -300, y: 40)
        let events = try made(.buttonDown(.left, at: place, clicks: 2), .buttonUp(.left, at: place, clicks: 2))
        XCTAssertEqual(events.map(\.type), [.leftMouseDown, .leftMouseUp])
        for event in events {
            XCTAssertEqual(event.location, place)
            XCTAssertEqual(event.getIntegerValueField(.mouseEventClickState), 2)
        }
    }

    func testTextGoesAlongWithTheKeyPress() throws {
        let text = "Grüße 世界 👩‍👩‍👧"
        for event in try made(.text(text)) {
            var length = 0
            var units = [UniChar](repeating: 0, count: 40)
            event.keyboardGetUnicodeString(maxStringLength: 40, actualStringLength: &length, unicodeString: &units)
            XCTAssertEqual(String(utf16CodeUnits: units, count: length), text)
        }
        XCTAssertThrowsError(try made(.text(String(repeating: "x", count: 21))), "more than one event can carry")
    }

    func testAKeyHasItsModifiersAsFlagsAndArrowsKeepTheirOwn() throws {
        let down = try XCTUnwrap(made(.keyDown(KeyChord(.named(.left), [.command, .shift]))).first)
        XCTAssertEqual(down.getIntegerValueField(.keyboardEventKeycode), Int64(kVK_LeftArrow))
        XCTAssertEqual(down.flags, [.maskCommand, .maskShift, .maskSecondaryFn, .maskNumericPad])
    }

    func testTheKeyThatWentDownComesUpAlsoWhenTheLayoutHasChanged() throws {
        var codes: [Int64] = []
        let layout = KeyboardLayout(), chord = KeyChord(.character("a"), .command)
        let poster = try EventPoster(layout: layout) { codes.append($0.getIntegerValueField(.keyboardEventKeycode)) }
        for code in [5, 9] as [UInt16] {
            layout.use(LayoutKeys(probes: [{ key, _ in key == code ? "a" : nil }]))
            if code == 5 { try poster.post(.keyDown(chord)) }
        }
        try poster.post(.keyUp(chord))
        try poster.post(.keyDown(chord))
        XCTAssertEqual(codes, [5, 5, 9])
    }

    /// With a Russian layout the key for "c" types a Cyrillic letter, which is no shortcut on a web page.
    func testALetterThatTheLayoutLacksGoesAlongWithItsKey() throws {
        func typed(_ chord: KeyChord) throws -> (code: Int64, text: String) {
            var made: [CGEvent] = []
            let layout = KeyboardLayout()
            layout.use(LayoutKeys(probes: [{ code, _ in code == 8 ? "с" : nil }, { code, _ in code == 8 ? "c" : nil }]))
            try EventPoster(layout: layout) { made.append($0) }.post(.keyDown(chord))
            let event = try XCTUnwrap(made.first)
            var length = 0
            var units = [UniChar](repeating: 0, count: 8)
            event.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &length, unicodeString: &units)
            return (event.getIntegerValueField(.keyboardEventKeycode), String(utf16CodeUnits: units, count: length))
        }
        let (code, text) = try typed(KeyChord(.character("c")))
        XCTAssertEqual(code, 8)
        XCTAssertEqual(text, "c", "the Latin letter")
        XCTAssertEqual(try typed(KeyChord(.character("c"), .shift)).text, "C")
    }

    func testACharacterNoKeyTypesIsAnErrorThatDoesNotNameIt() throws {
        XCTAssertThrowsError(try made(.keyDown(KeyChord(.character("🍓"))))) {
            XCTAssertEqual($0 as? HandsFailure, .system("this keyboard layout has no such key"))
        }
    }

    func testScrollingDownMovesTheContentUpByPoints() throws {
        let event = try XCTUnwrap(made(.scroll(down: 100, right: 30, at: CGPoint(x: 7, y: 8))).first)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1), -100)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2), -30)
        XCTAssertEqual(event.location, CGPoint(x: 7, y: 8))
    }
}
