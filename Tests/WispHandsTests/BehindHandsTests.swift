import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// One step at a time in a window of Mail that the person has left: they write in Pages. Whatever cannot be done there without their mouse and
/// keyboard throws `NeedsHands`, and then nothing has arrived anywhere.
final class BehindHandsTests: XCTestCase {
    private let mac = FakeMac()
    private var mail = MacNode(mac: FakeMac(), id: 0), letter = MacNode(mac: FakeMac(), id: 0)
    private let selectAll = KeyChord(.character("a"), .command)

    private func row(_ y: Double) -> CGRect { CGRect(x: 100, y: y, width: 300, height: 24) }

    override func setUp() {
        mail = mac.addApp("Mail", "com.apple.mail", window: "Inbox")
        letter = mac.add("AXTextArea", "Letter", at: row(200), in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter"))
        mac.putFocus(on: letter)
    }

    /// The task begins in Mail. The person goes to Pages, or to `window` of the same app, and then the step is aimed at and carried out.
    @discardableResult
    private func perform(
        _ line: @autoclosure () -> HandCommand, using window: MacNode? = nil, meanwhile: () -> Void = {}
    ) async throws -> HandsEffect {
        mac.away = []
        mac.bringUp(mail.id)
        let reader = ElementReader(desktop: mac, waking: mac)
        let list = try await reader.preview(isNew: true)
        await reader.adopt(list)
        await reader.work(in: list.app)
        window.map(mac.personClicks) ?? mac.personGoes(to: "Pages")
        meanwhile()
        let command = line()
        let hands = MacHands(
            desktop: mac, node: { await reader.node(for: $0) }, apps: mac, waking: mac,
            pauseInputMethod: { [mac] in
                mac.inputMethodPauses += 1
                return nil
            }
        )
        let aim = try await reader.aim(command, on: [FakeMac.screen])
        return try await hands.perform(command, aim: aim, mayTakeFront: false, through: InputGate(poster: mac))
    }

    private func assertNeedsHands(
        _ command: HandCommand, using window: MacNode? = nil, _ message: String = "", line: UInt = #line, meanwhile: () -> Void = {}
    ) async {
        await assertFails(command, with: NeedsHands(), using: window, message, line: line, meanwhile: meanwhile)
    }

    private func assertFails<Failure: Error & Equatable>(
        _ command: HandCommand, with expected: Failure, using window: MacNode? = nil, _ message: String = "", line: UInt = #line,
        meanwhile: () -> Void = {}
    ) async {
        do {
            try await perform(command, using: window, meanwhile: meanwhile)
            XCTFail("it was done \(message)", line: line)
        } catch { XCTAssertEqual(error as? Failure, expected, "\(error) \(message)", line: line) }
        XCTAssertEqual(mac.value(letter), "", message, line: line)
    }

    private let one = HandTarget.element(ElementID(1))
    private func pixel(_ y: Double) -> HandTarget { .pixel(PicturePixel(x: 150, y: y + 10)) }

    override func tearDown() {
        XCTAssertEqual(mac.postedToScreen, [], "their pointer and keyboard are theirs")
    }

    // MARK: - Clicks

    func testAButtonIsPressedAndAFieldTakesTheFocus() async throws {
        let sent = CallNotes()
        mac.add("AXButton", "Send", at: row(100), in: mail) { $0.act = { _ in sent.all.append("sent") } }
        let field = mac.add("AXTextField", "Subject", at: row(140), in: mail)
        try await perform(.click(one))
        try await perform(.click(pixel(100)))
        XCTAssertEqual(sent.all, ["sent", "sent"])
        try await perform(.click(.element(ElementID(2))))
        XCTAssertEqual(mac.focus(of: "Mail"), field.id)
        XCTAssertEqual(mac.frontName, "Pages")
    }

    func testARowIsSelectedAndReadBack() async throws {
        let row = mac.add("AXRow", "Monday", at: row(100), in: mail)
        try await perform(.click(one))
        XCTAssertEqual(mac.item(row)?.isSelected, true)
        mac.change(row) { ($0.isDeaf, $0.isSelected) = (true, false) }
        await assertNeedsHands(.click(one), "it says yes and does nothing")
    }

    func testWhatHasNoWayFromBehindNeedsTheHands() async {
        mac.add("AXButton", "Send", at: row(100), in: mail) { $0.act = { _ in XCTFail("pressed") } }
        mac.add("AXSlider", "Volume", at: row(140), in: mail)
        mac.addMenu("File", [("Close", "w")]) { _ in XCTFail("chosen") }
        let commands: [HandCommand] = [
            .click(one, .double), .click(.element(ElementID(2))), .drag(from: one, to: pixel(140)), .menu(["File", "Close"]), .click(pixel(300)),
            .key(KeyChord(.character("w"), .command)), .key(KeyChord(.character("c"), .control)),
        ]
        for command in commands { await assertNeedsHands(command, "\(command)") }
        await assertNeedsHands(.click(one, .right), "its menu would have their keyboard")
        XCTAssertEqual(mac.posted, [])
    }

    /// Its menu would have the keyboard while Claude thinks.
    func testAPopUpIsNotOpened() async {
        mac.add("AXPopUpButton", "Country", at: row(100), in: mail) { $0.act = { _ in XCTFail("opened") } }
        await assertFails(.click(one), with: HandsFailure.opensMenu)
        await assertFails(.click(pixel(100)), with: HandsFailure.opensMenu)
        await assertNeedsHands(.type(text: "Norway", into: one), "in one step it only takes a moment")
        await assertNeedsHands(.type(text: "Norway", into: pixel(100)))
    }

    func testADimmedButtonFailsAsInFront() async {
        mac.add("AXButton", "Send", at: row(100), in: mail) { ($0.isEnabled, $0.act) = (false, { _ in XCTFail("pressed") }) }
        await assertFails(.click(pixel(100)), with: HandsFailure.dimmed)
    }

    /// A click there places the cursor, and nobody can say where in the text that would be.
    func testAPixelInATextWithWordsNeedsTheHands() async throws {
        let body = mac.add("AXTextArea", "Message", at: row(100), in: mail)
        try await perform(.click(pixel(100)))
        XCTAssertEqual(mac.focus(of: "Mail"), body.id)
        mac.change(body) { $0.value = "Dear Ann, dear Bob" }
        await assertNeedsHands(.click(pixel(100)))
    }

    // MARK: - Another window of the same app

    /// Mail with a second window over the one of the task, which the person uses.
    private func mailWithTheirs() -> (theirs: MacNode, field: MacNode) {
        let theirs = mac.openWindow("Re: Rent", in: "Mail")
        let field = mac.add("AXTextArea", "Message", at: row(100), in: theirs) { $0.value = "Dear" }
        mac.putFocus(on: field)
        mac.personClicks(mail)
        return (theirs, field)
    }

    /// Keys go to the window that the app names as its focused one, whatever they are addressed to.
    func testAShortcutDoesNotReachTheOtherWindowOfTheApp() async throws {
        let body = mac.add("AXTextArea", "Note", at: row(100), in: mail)
        mac.putFocus(on: body)
        let (theirs, field) = mailWithTheirs()
        mac.addMenu("Edit", [("Delete", nil)]) { _ in XCTFail("chosen") }
        let commands: [HandCommand] = [
            .key(KeyChord(.character("w"), .command)), .key(selectAll), .key(KeyChord(.named(.delete))), .menu(["Edit", "Delete"]),
            .key(KeyChord(.named(.enter))), .type(text: "Hello"), .type(text: "Hello", into: one),
        ]
        for command in commands { await assertNeedsHands(command, using: theirs, "\(command)") }
        XCTAssertEqual(mac.value(field), "Dear")
        XCTAssertEqual(mac.value(body), "")
        XCTAssertEqual(mac.posted, [])
    }

    func testAPixelBehindNeverPressesTheOtherWindowOfTheApp() async throws {
        let archived = CallNotes()
        let (theirs, _) = mailWithTheirs()
        mac.add("AXButton", "Delete", at: row(300), in: theirs) { $0.act = { _ in archived.all.append("deleted") } }
        await assertNeedsHands(.click(pixel(300)), using: theirs)
        mac.add("AXButton", "Archive", at: row(300), in: mail) { $0.act = { _ in archived.all.append("archived") } }
        try await perform(.click(pixel(300)), meanwhile: {
            mac.personClicks(theirs)
            mac.personGoes(to: "Pages")
        })
        XCTAssertEqual(archived.all, ["archived"], "the one that Claude saw")
    }

    /// Their app is the active one. A window that a button opens there would have their keys at once, so that needs a loan. A checkbox opens nothing.
    func testAButtonInTheAppThatTheyUseNeedsTheHands() async throws {
        let box = mac.add("AXCheckBox", "Read", at: row(60), in: mail) { $0.value = "0" }
        mac.add("AXButton", "Reply", at: row(100), in: mail) { $0.act = { _ in XCTFail("pressed") } }
        mac.add("AXLink", "Form", at: row(140), in: mail) { $0.act = { _ in XCTFail("pressed") } }
        let (theirs, _) = mailWithTheirs()
        for number in [2, 3] { await assertNeedsHands(.click(.element(ElementID(number))), using: theirs) }
        try await perform(.click(one), using: theirs)
        XCTAssertEqual(mac.value(box), "1")
    }

    /// They looked something up in another mail and went back to Pages. Then nobody uses the app, and the window of the task takes its keys back.
    func testTheWindowTakesTheKeysBackOnceNobodyUsesTheApp() async throws {
        let body = mac.add("AXTextArea", "Note", at: row(100), in: mail)
        mac.putFocus(on: body)
        let (theirs, field) = mailWithTheirs()
        try await perform(.type(text: "Milk"), meanwhile: {
            mac.personClicks(theirs)
            mac.personGoes(to: "Pages")
        })
        XCTAssertEqual([mac.value(body), mac.value(field)], ["Milk", "Dear"])
        XCTAssertEqual(mac.frontName, "Pages")
    }

    // MARK: - Typing

    func testAFieldIsReplacedByItsRangeAndNotByCmdA() async throws {
        let field = mac.add("AXTextField", "Subject", at: row(100), in: mail) { $0.value = "Old" }
        try await perform(.type(text: "New", into: one))
        XCTAssertEqual(mac.value(field), "New")
        XCTAssertFalse(mac.posted.contains(.keyDown(selectAll)))
        try await perform(.type(text: "Newer", into: pixel(100)))
        XCTAssertEqual(mac.value(field), "Newer")
        try await perform(.type(text: "", into: one))
        XCTAssertEqual(mac.value(field), "")
    }

    func testATextIsAddedAtTheCursorOfAnArea() async throws {
        let body = mac.add("AXTextArea", "Message", at: row(100), in: mail) { $0.value = "Dear Ann," }
        try await perform(.type(text: "\nsee you at 8 👍", into: one))
        XCTAssertEqual(mac.value(body), "Dear Ann,\nsee you at 8 👍")
    }

    /// Then the real keyboard has to do it, and that must not find a Return already sent.
    func testAFieldThatTakesNothingNeedsTheHands() async throws {
        let field = mac.add("AXTextField", "Search", at: row(100), in: mail) { $0.value = "" }
        mac.change(field) { $0.isDeaf = true }
        await assertNeedsHands(.type(text: "Milk\n", into: one))
        XCTAssertFalse(mac.posted.contains(.keyDown(KeyChord(.named(.enter)))))
        let full = mac.add("AXTextField", "Subject", at: row(140), in: mail) { ($0.value, $0.isDeaf) = ("Old", true) }
        await assertNeedsHands(.type(text: "New", into: .element(ElementID(2))), "all of it cannot be selected")
        XCTAssertEqual(mac.value(full), "Old")
    }

    func testNoInputMethodIsSwitchedOffBehind() async throws {
        mac.add("AXTextArea", "Message", at: row(100), in: mail)
        try await perform(.type(text: "Milk", into: one))
        try await perform(.key(KeyChord(.character("x"))))
        XCTAssertEqual(mac.inputMethodPauses, 0, "it is on or off for the whole Mac, and they may be writing Japanese")
    }

    func testAPasswordFieldGetsNothingAndTheirsDoesNotMatter() async throws {
        let password = mac.add("AXTextField", at: row(100), in: mail) { $0.subrole = "AXSecureTextField" }
        await assertFails(.type(text: "hunter2", into: one), with: HandsFailure.passwordField)
        mac.putFocus(on: password)
        await assertFails(.type(text: "hunter2"), with: HandsFailure.passwordField)
        XCTAssertEqual(mac.value(password), "")
        // The person signs in somewhere else meanwhile.
        let body = mac.add("AXTextArea", "Message", at: row(140), in: mail)
        let theirs = mac.add("AXTextField", at: row(400), in: MacNode(mac: mac, id: mac.root(of: letter.id))) { $0.subrole = "AXSecureTextField" }
        try await perform(.type(text: "Milk", into: .element(ElementID(2))), meanwhile: { mac.putFocus(on: theirs) })
        XCTAssertEqual(mac.value(body), "Milk")
    }

    func testTextWithoutAFieldNeedsSomebodyWhoCanSay() async {
        await assertNeedsHands(.type(text: "Milk"), "no focus is known, so nobody knows where it would go")
    }

    // MARK: - Keys

    func testPlainKeysAndThoseThatMoveInATextAreSent() async throws {
        let moved = CallNotes()
        let left = KeyChord(.named(.left), .command)
        mac.apps["Mail"]?.shortcuts = [KeyChord(.named(.pageDown)): { _ in moved.all.append("page") }]
        let field = mac.add("AXTextField", "Subject", at: row(100), in: mail) { $0.value = "Old" }
        mac.putFocus(on: field)
        try await perform(.key(KeyChord(.named(.pageDown)), times: 2))
        XCTAssertEqual(moved.all, ["page", "page"])
        try await perform(.key(left))
        XCTAssertEqual(mac.posted.last, .keyUp(left))
        try await perform(.key(selectAll))
        try await perform(.key(KeyChord(.named(.delete))))
        XCTAssertEqual(mac.value(field), "")
    }

    /// In the Finder cmd+down opens and cmd+delete throws away. Those are items of a menu, which would do nothing.
    func testThoseKeysNeedTheHandsOutsideOfAText() async {
        let table = mac.add("AXTable", at: row(100), in: mail)
        mac.lock.withLock { mac.setFocus(to: table.id) }
        for key in [NamedKey.down, .delete] { await assertNeedsHands(.key(KeyChord(.named(key), .command)), key.rawValue) }
        await assertNeedsHands(.key(selectAll))
        XCTAssertEqual(mac.posted, [])
    }

    /// A Return that is sent to a sheet does nothing.
    func testReturnInASheetBehindPressesItsDefaultButton() async throws {
        let pressed = CallNotes()
        let sheet = mac.add("AXSheet", "Save changes?", at: row(100), in: mail)
        let save = mac.add("AXButton", "Save", at: row(100), in: sheet) { $0.act = { _ in pressed.all.append("save") } }
        let cancel = mac.add("AXButton", "Cancel", at: row(100), in: sheet) { $0.act = { _ in pressed.all.append("cancel") } }
        let name = mac.add("AXTextField", "Name", at: row(110), in: sheet)
        mac.change(sheet) { ($0.defaultButton, $0.cancelButton) = (save.id, cancel.id) }
        mac.putFocus(on: name)
        try await perform(.key(KeyChord(.named(.enter))))
        try await perform(.key(KeyChord(.named(.escape))))
        XCTAssertEqual(pressed.all, ["save", "cancel"])
        XCTAssertEqual(mac.posted, [])
        try await perform(.type(text: "Letter\n"))
        XCTAssertEqual(mac.value(name), "Letter")
        XCTAssertEqual(pressed.all, ["save", "cancel", "save"], "in a text as well")
        let area = mac.add("AXTextArea", "Comment", at: row(110), in: sheet)
        mac.putFocus(on: area)
        try await perform(.key(KeyChord(.named(.enter))))
        XCTAssertEqual(mac.value(area), "\n", "there it is a new line")
        XCTAssertEqual(pressed.all.count, 3)
    }

    // MARK: - The wheel

    func testTheWheelGoesToTheWindowOfTheTask() async throws {
        mac.add("AXTextArea", "Message", at: row(100), in: mail)
        try await perform(.scroll(.down, steps: 3))
        try await perform(.scroll(.up, steps: 1, at: one))
        XCTAssertEqual(mac.scrolled, ["Mail": 200])
        XCTAssertFalse(mac.posted.contains { if case .move = $0 { return true } else { return false } })
        await assertFails(.scroll(.down, at: .pixel(PicturePixel(x: 1500, y: 950))), with: HandsFailure.gone, "beside the window")
    }

    // MARK: - Panels and other desktops

    func testAFilePanelNeedsTheFront() async {
        mac.add("AXButton", "Send", at: row(100), in: mail) { $0.act = { _ in XCTFail("pressed") } }
        let field = mac.add("AXTextField", "Subject", at: row(140), in: mail)
        mac.putFocus(on: field)
        mac.isFilePanelOpen = true
        for command in [HandCommand.click(one), .type(text: "x"), .key(KeyChord(.named(.enter))), .scroll(.down)] {
            await assertNeedsHands(command, "\(command)")
        }
        XCTAssertEqual(mac.posted, [])
    }

    func testOnAnotherDesktopItPressesAndTypesAndNothingElse() async throws {
        let sent = CallNotes()
        mac.add("AXButton", "Send", at: row(100), in: mail) { $0.act = { _ in sent.all.append("sent") } }
        let field = mac.add("AXTextField", "Subject", at: row(140), in: mail)
        mac.putFocus(on: field)
        let swipe = { self.mac.moveToAnotherDesktop(self.mail) }
        try await perform(.click(one), meanwhile: swipe)
        XCTAssertEqual(sent.all, ["sent"])
        await assertFails(.scroll(.down), with: HandsFailure.onlyInFront, meanwhile: swipe)
        await assertFails(.key(KeyChord(.character("n"), .command)), with: HandsFailure.onlyInFront, meanwhile: swipe)
    }
}
