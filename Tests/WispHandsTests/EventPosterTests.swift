import Carbon.HIToolbox
import WispHandsCore
import XCTest
@testable import WispHands

/// Makes real events and looks at them. None is posted.
@MainActor
final class EventPosterTests: XCTestCase {
    private func made(_ events: InputEvent...) throws -> [CGEvent] {
        var made: [CGEvent] = []
        let poster = try EventPoster(layout: KeyboardLayout()) { event, _ in made.append(event) }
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
        let poster = try EventPoster(layout: layout) { event, _ in codes.append(event.getIntegerValueField(.keyboardEventKeycode)) }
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
            try EventPoster(layout: layout) { event, _ in made.append(event) }.post(.keyDown(chord))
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

    // MARK: - To one process

    private func sent(_ event: InputEvent, singleLetters: Bool = false) throws -> [CGEvent] {
        var made: [CGEvent] = []
        let target = EventTarget.process(ProcessTarget(pid: 1, window: 77, corner: CGPoint(x: 100, y: 200), takesSingleLetters: singleLetters))
        let poster = try EventPoster(layout: KeyboardLayout()) { event, to in
            XCTAssertEqual(to, target)
            made.append(event)
        }
        try poster.post(event, to: target)
        return made
    }

    private func text(_ event: CGEvent) -> String {
        var length = 0
        var units = [UniChar](repeating: 0, count: 40)
        event.keyboardGetUnicodeString(maxStringLength: 40, actualStringLength: &length, unicodeString: &units)
        return String(utf16CodeUnits: units, count: length)
    }

    /// Without the number and the place in the window a click or the wheel is lost.
    func testClicksAndTheWheelCarryTheWindowAndThePlaceInIt() throws {
        let place = CGPoint(x: 150, y: 260), number = try XCTUnwrap(CGEventField(rawValue: 51))
        let events = try [InputEvent.buttonDown(.left, at: place), .drag(.left, to: place), .scroll(down: 100, right: 0, at: place)].flatMap { try sent($0) }
        XCTAssertEqual(events.map(\.type), [.leftMouseDown, .leftMouseDragged, .scrollWheel])
        for event in events {
            XCTAssertEqual(event.getIntegerValueField(number), 77)
            XCTAssertEqual(event.location, place)
            XCTAssertEqual(WindowCalls.place(of: event), CGPoint(x: 50, y: 60))
            XCTAssertEqual(event.getIntegerValueField(.eventSourceUserData), HandsEventTag.value)
        }
        XCTAssertEqual(try made(.scroll(down: 100, right: 0, at: place)).first?.getIntegerValueField(number), 0, "macOS finds the window itself")
    }

    /// Firefox and Chromium look at the character of these two.
    func testReturnAndTabCarryTheirCharacter() throws {
        XCTAssertEqual(try sent(.keyDown(KeyChord(.named(.enter)))).map(text), ["\r"])
        XCTAssertEqual(try sent(.keyDown(KeyChord(.named(.tab)))).map(text), ["\t"])
        XCTAssertEqual(try sent(.keyDown(KeyChord(.named(.tab), .shift))).first?.flags, .maskShift)
    }

    /// Chromium drops an event with more than one letter in a window that somebody has used and left. An emoji goes as its two halves.
    func testAPageOfChromiumGetsEachLetterByItself() throws {
        XCTAssertEqual(try sent(.text("Milk")).map(text), ["Milk", "Milk"])
        let events = try sent(.text("né👍"), singleLetters: true)
        XCTAssertEqual(events.map(\.type), Array(repeating: [.keyDown, .keyUp], count: 4).flatMap { $0 })
        var units: [UniChar] = []
        for event in events where event.type == .keyDown {
            var length = 0
            var unit = [UniChar](repeating: 0, count: 4)
            event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &unit)
            XCTAssertEqual(length, 1)
            units.append(unit[0])
        }
        XCTAssertEqual(String(utf16CodeUnits: units, count: units.count), "né👍")
    }

    /// The counters of macOS may count it, and it is not the person's.
    func testOnlyWhatGoesToTheScreenIsNoted() throws {
        var notes = 0
        let poster = try EventPoster(layout: KeyboardLayout(), onPost: { notes += 1 }) { _, _ in }
        try poster.post(.text("a"), to: .process(ProcessTarget(pid: 1)))
        XCTAssertEqual(notes, 0)
        try poster.post(.text("a"))
        XCTAssertEqual(notes, 1)
    }

    func testScrollingDownMovesTheContentUpByPoints() throws {
        let event = try XCTUnwrap(made(.scroll(down: 100, right: 30, at: CGPoint(x: 7, y: 8))).first)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1), -100)
        XCTAssertEqual(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2), -30)
        XCTAssertEqual(event.location, CGPoint(x: 7, y: 8))
    }
}
