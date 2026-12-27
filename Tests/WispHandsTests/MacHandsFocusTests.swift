import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Where typed text may land, and where not: what has the focus right before each stretch decides.
final class MacHandsFocusTests: XCTestCase {
    private let bench = HandsTestBench()
    private let one = HandTarget.element(ElementID(1))
    private let pixel = HandTarget.pixel(PicturePixel(x: 1, y: 1))
    private let long = String(repeating: "x", count: 1_000)

    private func area(x: Double = 0, _ role: String = "AXTextArea") -> HandsTestNode {
        HandsTestNode(role, frame: CGRect(x: x, y: 0, width: 200, height: 100))
    }

    // MARK: - Letters that would be shortcuts

    func testNoTextWhereLettersAreShortcuts() async {
        for role in ["AXWebArea", "AXRow", "AXButton", "AXLink", "AXCheckBox", "AXRadioButton", "AXMenuItem", "AXPopUpButton"] {
            let bench = HandsTestBench()
            bench.desktop.focus = HandsTestNode(role)
            let events = await bench.assertFails(.type(text: "See you at 8 #"), HandsFailure.noFocus)
            XCTAssertEqual(events, [], role)
        }
    }

    func testAFieldThatOpensAfterTheClickIsWaitedFor() async throws {
        bench.desktop.focus = HandsTestNode("AXWebArea")
        var looks = 0
        bench.onSleep = { [bench] in
            looks += 1
            if looks == 50 { bench.desktop.focus = HandsTestNode("AXTextArea") }
        }
        try await bench.perform(.type(text: "See you at 8"))
        XCTAssertEqual(bench.poster.text, "See you at 8")
    }

    func testTablesAndPagesThatCanBeEditedTakeText() async throws {
        let page = HandsTestNode("AXWebArea")
        page.canBeEdited = true
        for focus in [HandsTestNode("AXTable"), HandsTestNode("AXCell"), HandsTestNode("AXGroup"), page] {
            let bench = HandsTestBench()
            bench.desktop.focus = focus
            try await bench.perform(.type(text: "12"))
            XCTAssertEqual(bench.poster.text, "12", focus.role)
        }
    }

    func testASingleLetterIsAShortcutAndMayGoToAPage() async throws {
        bench.desktop.focus = HandsTestNode("AXWebArea")
        try await bench.perform(.key(KeyChord(.character("c"))))
        XCTAssertEqual(bench.poster.pressed, [KeyChord(.character("c"))])
    }

    func testReturnMayPressTheButtonThatTabHasLedTo() async throws {
        bench.desktop.focus = HandsTestNode("AXButton", "Send")
        try await bench.perform(.type(text: "\n"))
        XCTAssertEqual(bench.poster.pressed, [KeyChord(.named(.enter))])
    }

    // MARK: - A focus that moves in the middle

    func testTheRestOfALongTextDoesNotGoIntoAnotherField() async {
        let chat = area(x: 500, "AXTextField")
        for target in [nil, one] {
            let bench = HandsTestBench()
            let field = area()
            bench.nodes[1] = field
            bench.desktop.focus = field
            bench.poster.onPost = { _ in bench.desktop.focus = chat }
            await bench.assertFails(.type(text: long, into: target), HandsFailure.focusLeft)
            XCTAssertEqual(bench.poster.text.count, 200, "the stretch that was under way")
        }
    }

    func testNothingIsTypedWhenSelectingAllHasMovedTheFocus() async {
        let field = area("AXTextField")
        bench.nodes[1] = field
        bench.desktop.focus = field
        bench.poster.onPost = { [bench, area] _ in bench.desktop.focus = area(500, "AXTextField") }
        await bench.assertFails(.type(text: "Ann", into: one), HandsFailure.noFocus)
        XCTAssertEqual(bench.poster.text, "")
    }

    func testAReturnInATextAreaDoesNotAllowAnotherField() async {
        bench.desktop.focus = area()
        bench.poster.onPost = { [bench, area] in if case .keyUp = $0 { bench.desktop.focus = area(500, "AXTextField") } }
        await bench.assertFails(.type(text: "Milk\nEggs"), HandsFailure.focusLeft)
        XCTAssertEqual(bench.poster.text, "Milk")
    }

    func testTabMayLeadToAnotherField() async throws {
        bench.desktop.focus = area("AXTextField")
        bench.poster.onPost = { [bench, area] in if case .keyUp = $0 { bench.desktop.focus = area(500, "AXTextField") } }
        try await bench.perform(.type(text: "Ann\tBerlin"))
        XCTAssertEqual(bench.poster.text, "AnnBerlin")
    }

    /// The next step is judged by what has the focus then.
    func testATabAtTheEndHasLedSomewhereWhenTheStepIsOver() async throws {
        let send = HandsTestNode("AXButton", "Send")
        bench.desktop.focus = area()
        var looks = 0
        bench.onSleep = { [bench] in
            guard !bench.poster.pressed.isEmpty else { return }
            looks += 1
            if looks == 6 { bench.desktop.focus = send }
        }
        try await bench.perform(.type(text: "See you at 8.\t"))
        XCTAssertEqual(bench.desktop.focus, send)
    }

    /// A page may draw a field anew while somebody types, and a field that shows suggestions may name one of them.
    func testTheSameFieldDrawnAnewAndItsSuggestionsAreStillIt() async throws {
        for next in [area("AXComboBox"), area(x: 500, "AXMenuItem"), HandsTestNode("AXGroup")] {
            let bench = HandsTestBench()
            bench.desktop.focus = area("AXTextField")
            bench.poster.onPost = { _ in bench.desktop.focus = next }
            try await bench.perform(.type(text: long + "\n"))
            XCTAssertEqual(bench.poster.text.count, 1_000, next.role)
            XCTAssertEqual(bench.poster.pressed.count, 1, next.role)
        }
    }

    // MARK: - A pixel that is no field

    func testAPixelBesideAFieldDoesNotTypeIntoTheFieldThatHadTheFocus() async {
        // A letter with the cursor in it, and a click on a label somewhere else.
        bench.desktop.focus = HandsTestNode("AXTextArea", frame: CGRect(x: 500, y: 500, width: 300, height: 300))
        await bench.assertFails(.type(text: "Berlin", into: pixel), HandsFailure.noFocus)
        XCTAssertEqual(bench.poster.text, "")
    }

    func testAButtonAtThePixelIsNotEvenClicked() async {
        for kind in [ElementKind.button, .link, .row, .checkbox] {
            let events = await bench.assertFails(.type(text: "Berlin", into: pixel), kind: kind, HandsFailure.noFocus)
            XCTAssertEqual(events, [], "\(kind)")
        }
    }

    func testACellAtThePixelTakesText() async throws {
        bench.desktop.focus = HandsTestNode("AXTable", frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        try await bench.perform(.type(text: "12", into: pixel), kind: .cell)
        XCTAssertEqual(bench.poster.text, "12")
        XCTAssertEqual(bench.poster.pressed, [], "nothing is selected and replaced")
    }

    // MARK: - Input methods

    func testAnInputMethodIsOffForASingleLetterToo() async throws {
        let notes = CallNotes()
        bench.inputMethod = notes
        try await bench.perform(.key(KeyChord(.character("c"))))
        XCTAssertEqual(notes.all, ["off", "on"])
        for chord in [KeyChord(.character("s"), .command), KeyChord(.named(.down)), KeyChord(.character("v"), .command)] {
            try await bench.perform(.key(chord))
        }
        XCTAssertEqual(notes.all, ["off", "on"], "shortcuts do not go through it")
    }

    // MARK: - Pasting

    func testPasteFromAMenuStaysOutOfAPasswordField() async throws {
        let paste = HandsTestNode("AXMenuItem", "Einsetzen und Stil anpassen"), copy = HandsTestNode("AXMenuItem", "Copy")
        let match = HandsTestNode("AXMenuItem", "Insert Clip")
        (paste.onPress, copy.onPress, match.onPress) = ({}, {}, {})
        match.letter = "V"
        let menu = HandsTestNode("AXMenu", children: [paste, copy, match])
        bench.desktop.bar = HandsTestNode("AXMenuBar", children: [HandsTestNode("AXMenuBarItem", "Edit", children: [menu])])
        bench.desktop.focus = HandsTestNode("AXSecureTextField")
        for item in [paste, match] {
            await bench.assertFails(.menu(["Edit", item.title]), kind: .item, name: item.title, HandsFailure.passwordField)
            bench.nodes[1] = item
            await bench.assertFails(.click(one), kind: .item, name: item.title, HandsFailure.passwordField)
            XCTAssertEqual(item.presses, 0)
        }
        await bench.assertFails(.click(pixel), kind: .item, name: "Paste", HandsFailure.passwordField)
        XCTAssertEqual(bench.poster.events, [])
        try await bench.perform(.menu(["Edit", "Copy"]), kind: .item, name: "Copy")
        XCTAssertEqual(copy.presses, 1)
        bench.desktop.focus = HandsTestNode("AXTextField")
        try await bench.perform(.menu(["Edit", "Einsetzen"]), kind: .item, name: paste.title)
        XCTAssertEqual(paste.presses, 1)
    }

    // MARK: - Dragging

    func testNothingIsDroppedIntoAWindowThatLiesOverTheTarget() async {
        let end = CGPoint(x: 90, y: 60)
        let file = HandsTestNode("AXRow", "Invoices"), folder = HandsTestNode("AXRow", "Archive")
        let call = HandsTestNode("AXWindow", "Call")
        (bench.nodes[1], bench.nodes[2]) = (file, folder)
        bench.desktop.topAt = { $0 == end ? call : file }
        let drag = HandCommand.drag(from: one, to: .element(ElementID(2)))
        let events = await bench.assertFails(drag, HandsFailure.covered)
        XCTAssertEqual(events, [], "the button never went down")

        // It comes up while the file is on its way.
        bench.desktop.topAt = { [bench] in
            guard $0 == end else { return file }
            return bench.poster.events.count > 5 ? call : folder
        }
        let late = await bench.assertFails(drag, HandsFailure.covered)
        XCTAssertEqual(late.suffix(2), [
            .drag(.left, to: HandsTestBench.point), .buttonUp(.left, at: HandsTestBench.point),
        ], "taken back")
    }

    /// The picture of the file under the pointer belongs to the app it came from.
    func testWhatIsDraggedDoesNotCoverTheTarget() async throws {
        let file = HandsTestNode("AXRow", "Invoices"), folder = HandsTestNode("AXRow", "Archive"), image = HandsTestNode("AXImage")
        let app = HandsTestNode("AXApplication", children: [HandsTestNode("AXWindow", children: [file, folder]), image])
        (bench.nodes[1], bench.nodes[2]) = (file, folder)
        bench.desktop.topAt = { [bench] in
            guard $0 == CGPoint(x: 90, y: 60) else { return file }
            return bench.poster.events.count > 5 ? image : folder
        }
        try await bench.perform(.drag(from: one, to: .element(ElementID(2))))
        XCTAssertEqual(app.children.count, 2, "keeps the tree alive")
        XCTAssertEqual(bench.poster.events.last, .buttonUp(.left, at: CGPoint(x: 90, y: 60)))
    }

    func testScrollingWithoutATargetIsMeantForTheAppThatWasInFront() async {
        bench.desktop.app = FrontApp(name: "Mail", bundleID: "com.apple.mail")
        let events = await bench.assertFails(.scroll(.down), HandsFailure.gone)
        XCTAssertEqual(events, [])
    }
}
