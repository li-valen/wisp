import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

final class MacHandsTypingTests: XCTestCase {
    private let bench = HandsTestBench()
    private let one = HandTarget.element(ElementID(1))
    private let selectAll = KeyChord(.character("a"), .command)
    private let password = HandsTestNode("AXTextField", subrole: "AXSecureTextField")

    /// A field or area with the number 1 that takes the focus when asked.
    private func place(_ role: String, children: [HandsTestNode] = []) -> HandsTestNode {
        let node = HandsTestNode(role, frame: CGRect(x: 0, y: 0, width: 200, height: 100), children: children)
        node.onTakeFocus = { [bench, unowned node] in bench.desktop.focus = node }
        bench.nodes[1] = node
        bench.desktop.top = node
        return node
    }

    func testTypesIntoWhatHasTheFocus() async throws {
        bench.desktop.focus = HandsTestNode("AXTextArea")
        try await bench.perform(.type(text: "Milk\nEggs"))
        XCTAssertEqual(bench.poster.events, [
            .text("Milk"), .keyDown(KeyChord(.named(.enter))), .keyUp(KeyChord(.named(.enter))), .text("Eggs"),
        ])
    }

    func testTypesInAppsThatDoNotSayWhereTheFocusIs() async throws {
        try await bench.perform(.type(text: "Milk"))
        XCTAssertEqual(bench.poster.text, "Milk")
    }

    func testNothingIsTypedIntoAnotherApp() async {
        bench.desktop.focus = HandsTestNode("AXTextArea")
        for app in [nil, FrontApp(name: "Mail", bundleID: "com.apple.mail")] {
            bench.desktop.app = app
            let events = await bench.assertFails(.type(text: "Milk"), HandsFailure.noFocus)
            XCTAssertEqual(events, [])
        }
    }

    func testANewWindowTitleIsStillTheSameApp() async throws {
        bench.desktop.app = FrontApp(name: "Notes", bundleID: "com.apple.Notes", window: "Milk")
        try await bench.perform(.type(text: "Milk"))
        XCTAssertEqual(bench.poster.text, "Milk")
    }

    func testAWindowThatOpensInBetweenGetsNoMoreThanTheCurrentStretch() async {
        bench.desktop.focus = HandsTestNode("AXTextArea")
        bench.poster.onPost = { [bench] _ in bench.desktop.app = FrontApp(name: "Mail", bundleID: "com.apple.mail") }
        await bench.assertFails(.type(text: String(repeating: "x", count: 1_000)), HandsFailure.noFocus)
        XCTAssertEqual(bench.poster.text.count, 200)
    }

    // MARK: - Into an element

    func testReplacesAOneLineFieldAfterItHasTheFocus() async throws {
        _ = place("AXTextField")
        try await bench.perform(.type(text: "Ann", into: one))
        XCTAssertEqual(bench.poster.events, [.keyDown(selectAll), .keyUp(selectAll), .text("Ann")])
    }

    func testAddsToATextAreaAndNeverSelectsAllThere() async throws {
        _ = place("AXTextArea")
        try await bench.perform(.type(text: "Ann", into: one))
        XCTAssertEqual(bench.poster.events, [.text("Ann")])
    }

    func testClicksAFieldThatDoesNotTakeTheFocusOtherwise() async throws {
        let field = place("AXTextField")
        field.onTakeFocus = {}
        bench.poster.onPost = { [bench] in if case .buttonUp = $0 { bench.desktop.focus = field } }
        try await bench.perform(.type(text: "Ann", into: one))
        XCTAssertEqual(bench.poster.events.count, 6)
        XCTAssertEqual(bench.poster.events.suffix(3), [.keyDown(selectAll), .keyUp(selectAll), .text("Ann")])
    }

    func testTypesNothingWhenTheFocusStaysSomewhereElse() async {
        let field = place("AXTextField")
        field.onTakeFocus = {}
        bench.desktop.focus = HandsTestNode("AXTextArea")
        await bench.assertFails(.type(text: "Ann", into: one), HandsFailure.noFocus)
        XCTAssertEqual(bench.poster.pressed, [])
        XCTAssertEqual(bench.poster.text, "")
    }

    func testAFieldInsideACombinedOneCountsAsIt() async throws {
        let inner = HandsTestNode("AXTextField")
        let combo = place("AXComboBox", children: [inner])
        combo.onTakeFocus = { [bench] in bench.desktop.focus = inner }
        try await bench.perform(.type(text: "Ann", into: one))
        XCTAssertEqual(bench.poster.text, "Ann")
    }

    func testAFocusThatComesLateIsWaitedFor() async throws {
        let field = place("AXTextField")
        var looks = 0
        field.onTakeFocus = {}
        bench.onSleep = { [bench] in
            looks += 1
            if looks == 5 { bench.desktop.focus = field }
        }
        try await bench.perform(.type(text: "Ann", into: one))
        XCTAssertEqual(bench.poster.events, [.keyDown(selectAll), .keyUp(selectAll), .text("Ann")], "no click was needed")
    }

    // MARK: - Into a place in the picture

    func testAPixelIsClickedAndAFieldThereReplaced() async throws {
        let field = place("AXTextField")
        bench.poster.onPost = { [bench] in if case .buttonUp = $0 { bench.desktop.focus = field } }
        try await bench.perform(.type(text: "Ann", into: .pixel(PicturePixel(x: 1, y: 1))), kind: .field)
        XCTAssertEqual(bench.poster.pressed, [selectAll])
        XCTAssertEqual(bench.poster.text, "Ann")
    }

    func testNothingIsReplacedWhereTheAppDoesNotSayWhatIsThere() async throws {
        try await bench.perform(.type(text: "Ann", into: .pixel(PicturePixel(x: 1, y: 1))))
        XCTAssertEqual(bench.poster.pressed, [])
        XCTAssertEqual(bench.poster.text, "Ann")
    }

    func testAFieldAtAPixelThatDoesNotGetTheFocusGetsNoText() async {
        bench.desktop.focus = HandsTestNode("AXTextArea", frame: CGRect(x: 500, y: 500, width: 10, height: 10))
        await bench.assertFails(.type(text: "Ann", into: .pixel(PicturePixel(x: 1, y: 1))), kind: .field, HandsFailure.noFocus)
        XCTAssertEqual(bench.poster.text, "")
    }

    // MARK: - Passwords

    func testNothingIsTypedIntoAPasswordField() async {
        bench.desktop.focus = password
        bench.nodes[1] = password
        let targets: [HandTarget?] = [nil, one, .pixel(PicturePixel(x: 1, y: 1))]
        for target in targets {
            await bench.assertFails(.type(text: "1234", into: target), HandsFailure.passwordField)
        }
        XCTAssertEqual(bench.poster.text, "")
        XCTAssertFalse(password.wasAskedForDetails)
    }

    func testProtectedTypingIsOnlyTrustedInAnOrdinaryField() async throws {
        bench.desktop.isTypingProtected = true
        for focus in [nil, HandsTestNode("AXWebArea")] {
            bench.desktop.focus = focus
            await bench.assertFails(.type(text: "Ann"), HandsFailure.passwordField)
        }
        bench.desktop.focus = HandsTestNode("AXTextField")
        try await bench.perform(.type(text: "Ann"))
        XCTAssertEqual(bench.poster.text, "Ann")
    }

    func testATabThatLeadsIntoAPasswordFieldEndsTheTyping() async {
        for role in ["AXTextField", "AXTextArea", "AXComboBox"] {
            let bench = HandsTestBench()
            bench.desktop.focus = HandsTestNode(role)
            var looks = 0
            bench.onSleep = { [password] in
                // The page needs a moment to move the focus after the Tab.
                guard bench.poster.pressed == [KeyChord(.named(.tab))] else { return }
                looks += 1
                if looks == 4 { bench.desktop.focus = password }
            }
            await bench.assertFails(.type(text: "ann\t1234"), HandsFailure.passwordField)
            XCTAssertEqual(bench.poster.text, "ann", role)
        }
    }

    func testReturnInATextAreaCostsNoWait() async throws {
        bench.desktop.focus = HandsTestNode("AXTextArea")
        var pauses = 0
        bench.onSleep = { pauses += 1 }
        try await bench.perform(.type(text: "a\nb\nc"))
        XCTAssertEqual(pauses, 5, "one after each text and each key")
    }

    // MARK: - Busy apps, input methods, stopping

    func testABusyAppIsAskedAgainButNotForever() async throws {
        bench.desktop.focus = HandsTestNode("AXTextArea")
        bench.desktop.busyAnswers = 3
        try await bench.perform(.type(text: "Milk"))
        XCTAssertEqual(bench.poster.text, "Milk")
        bench.desktop.busyAnswers = 1_000
        await bench.assertFails(.type(text: "Eggs"), HandsFailure.notAnswering)
        XCTAssertEqual(bench.poster.text, "Milk")
    }

    func testAnInputMethodIsOffWhileTypingAndOnAgainAlsoAfterAFailure() async throws {
        let notes = CallNotes()
        bench.inputMethod = notes
        bench.poster.onPost = { if case .text = $0 { notes.all.append("text") } }
        try await bench.perform(.type(text: "Milk"))
        XCTAssertEqual(notes.all, ["off", "text", "on"])
        bench.desktop.focus = password
        await bench.assertFails(.type(text: "Milk"), HandsFailure.passwordField)
        XCTAssertEqual(notes.all, ["off", "text", "on", "off", "on"])
    }

    func testAFocusThatLeavesRightBeforeTypingCostsNothing() async {
        let field = place("AXTextField")
        let notes = CallNotes()
        bench.inputMethod = notes
        bench.desktop.focus = field
        // The only pause before the typing is the one for the input method.
        bench.onSleep = { [bench] in bench.desktop.focus = HandsTestNode("AXTextArea") }
        let events = await bench.assertFails(.type(text: "Ann", into: one), HandsFailure.noFocus)
        XCTAssertEqual(events, [])
        XCTAssertEqual(notes.all, ["off", "on"])
    }

    func testStoppingEndsALongTextAtOnce() async {
        bench.poster.onPost = { [bench] _ in
            guard bench.poster.events.count == 3 else { return }
            DispatchQueue.global().async { try? bench.gate.stop(.escape) }
        }
        bench.onSleep = { [bench] in
            if bench.poster.events.count == 3 { while bench.gate.stopReason == nil { usleep(100) } }
        }
        let events = await bench.assertFails(.type(text: String(repeating: "x", count: 4_000)), HandsStopped(reason: .escape))
        XCTAssertEqual(events.count, 3)
    }
}
