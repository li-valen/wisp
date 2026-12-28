import AppKit
import SwiftUI
import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// What the panel points the user to, and where it cuts a long answer.
@MainActor
final class PanelStateTests: XCTestCase {
    private var defaults = UserDefaults.standard
    /// A path as the name keeps the settings out of the user's preferences.
    private let folder = FileManager.default.temporaryDirectory.appending(path: "PanelStateTests-\(UUID().uuidString)")

    override func setUp() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        defaults.set(true, forKey: "hasTakenPicture")
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: folder) }

    private func permissions(_ granted: Set<Permissions.Kind>) -> Permissions {
        Permissions(defaults: defaults, reader: PermissionReader(
            screen: { granted.contains(.screen) }, microphone: { granted.contains(.microphone) },
            speech: { granted.contains(.speech) }, accessibility: { granted.contains(.accessibility) }
        ))
    }

    private func next(_ granted: Set<Permissions.Kind>, isShortcutBroken: Bool = false, plan: PlanStatus? = .ready) -> SetupStep? {
        SetupStep.next(
            permissions: permissions(granted), isShortcutBroken: isShortcutBroken, connection: ConnectionState(choice: .plan, plan: plan)
        )
    }

    // MARK: - The next step

    func testFirstOpenPermissionIsNext() {
        XCTAssertEqual(next([], plan: .signedOut), .allow(.screen))
        XCTAssertEqual(next([.screen, .accessibility], plan: .signedOut), .allow(.microphone))
    }

    func testBrokenShortcutIsNextAlthoughItsSwitchIsOn() {
        XCTAssertEqual(next(Set(Permissions.Kind.allCases), isShortcutBroken: true, plan: .signedOut), .allow(.accessibility))
    }

    func testConnectionIsNextAfterThePermissions() {
        XCTAssertEqual(next(Set(Permissions.Kind.allCases), plan: .signedOut), .connect)
        XCTAssertEqual(next(Set(Permissions.Kind.allCases), plan: .missingCLI), .connect)
    }

    func testNothingIsNextOnceEverythingWorks() {
        XCTAssertNil(next(Set(Permissions.Kind.allCases)))
        XCTAssertNil(next(Set(Permissions.Kind.allCases), plan: nil), "the first check is still running")
    }

    // MARK: - The status line

    private func status(
        _ granted: Set<Permissions.Kind>, shortcut: HotkeyGate.Status = .ready, plan: PlanStatus? = .ready, hasPicture: Bool = true
    ) -> String {
        defaults.set(hasPicture, forKey: "hasTakenPicture")
        return IdleMessage.text(
            permissions: permissions(granted), shortcut: shortcut, connection: ConnectionState(choice: .plan, plan: plan)
        )
    }

    func testTheStatusLineAgreesWithTheCoralButton() {
        let all = Set(Permissions.Kind.allCases)
        XCTAssertTrue(status(all).hasPrefix("Hold Control and Option"))
        for shortcut in [HotkeyGate.Status.ready, .voiceOver] {
            XCTAssertEqual(status(all, shortcut: shortcut, hasPicture: false), "One step is left: click Continue below.")
        }
        XCTAssertTrue(status([.screen], shortcut: .notAllowed, hasPicture: false).contains("Turn on the rest"), "an Allow button is next")
        XCTAssertTrue(status(all, plan: .signedOut, hasPicture: false).hasPrefix("Finish the setup"))
        XCTAssertTrue(status(all, shortcut: .voiceOver).contains("VoiceOver"))
        XCTAssertTrue(status(all, shortcut: .notAllowed).contains("not working"))
    }

    func testThePanelOnlyPromisesTheDoubleTapWhileItWorks() {
        XCTAssertTrue(MoreSection.wayBack(isShortcutOn: true).contains("twice"))
        XCTAssertFalse(MoreSection.wayBack(isShortcutOn: false).contains("Control"))
    }

    // MARK: - Cutting a long answer

    func testCutGoesThroughTheMiddleOfALine() {
        let lines = AnswerText.Cut.height / AnswerText.Cut.lineHeight
        XCTAssertEqual(lines - lines.rounded(.down), 0.5, accuracy: 0.01)
    }

    func testLineHeightIsThatOfTheBodyFont() {
        let one = NSHostingView(rootView: Text("Ag").font(Theme.bodyFont)).fittingSize.height
        let two = NSHostingView(rootView: Text("Ag\nAg").font(Theme.bodyFont)).fittingSize.height
        XCTAssertEqual(two - one, AnswerText.Cut.lineHeight, accuracy: 0.01)
    }

    func testShortAnswerIsNotCut() {
        XCTAssertEqual(AnswerText.Cut.height(for: 48), 48)
        XCTAssertEqual(AnswerText.Cut.height(for: 176), 176)
        XCTAssertEqual(AnswerText.Cut.height(for: 192), AnswerText.Cut.height)
    }

    func testArrowAlwaysMovesOn() {
        for offset in stride(from: CGFloat(-20), through: 600, by: 7) {
            let page = CGFloat(AnswerText.Cut.nextPage(after: offset)) * AnswerText.Cut.page
            XCTAssertGreaterThanOrEqual(page - offset, AnswerText.Cut.lineHeight)
            XCTAssertLessThanOrEqual(page - offset, AnswerText.Cut.page + 20)
        }
    }

    // MARK: - Typing

    func testHintHasTheColorOfTheThemeAlsoInDarkMode() throws {
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            let field = try TypingScene(appearance: appearance).field
            let hint = try XCTUnwrap(field.placeholderAttributedString)
            let color = try XCTUnwrap(hint.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor)
            XCTAssertEqual(hint.string, "Ask")
            XCTAssertEqual(color.usingColorSpace(.sRGB)?.redComponent ?? 0, Theme.ink.softInk.red, accuracy: 0.01)
            XCTAssertEqual(field.accessibilityLabel(), "Ask")
        }
    }

    func testTypingReachesTheAppAndReturnSubmits() throws {
        let scene = try TypingScene()
        try scene.type("why")
        XCTAssertEqual(scene.model.text, "why")
        scene.pressReturn()
        XCTAssertEqual(scene.model.submitted, ["why"])
        XCTAssertEqual(scene.field.stringValue, "", "the app empties the field")
        try scene.type("and then")
        XCTAssertEqual(scene.model.text, "and then", "typing goes on after a question")
    }

    /// AppKit does not tell the field about an undo, and Return must not send what is no longer there.
    func testOnlyWhatIsInTheFieldIsSent() throws {
        let scene = try TypingScene()
        try scene.type("Delete my draft to Anna?")
        let undo = try XCTUnwrap(scene.editor?.undoManager)
        XCTAssertTrue(undo.canUndo)
        undo.undo()
        scene.settle()
        XCTAssertEqual(scene.field.stringValue, "")
        XCTAssertEqual(scene.model.text, "", "the button goes grey, too")
        scene.pressReturn()
        XCTAssertEqual(scene.model.submitted, [""], "the app gets what is in the field, and asks nothing")
        undo.redo()
        scene.settle()
        XCTAssertEqual(scene.model.text, scene.field.stringValue)
    }

    func testUndoAfterAQuestionLeavesTheFieldAndTheAppInStep() throws {
        let scene = try TypingScene()
        try scene.type("why")
        scene.pressReturn()
        scene.editor?.undoManager?.undo()
        scene.settle()
        XCTAssertEqual(scene.model.text, scene.field.stringValue)
    }

    /// Pinyin and the like: the letters are in the field before they are final, and the hint must not cover them.
    func testComposingIsNotDisturbed() throws {
        let scene = try TypingScene()
        try scene.type("")
        let everywhere = NSRange(location: NSNotFound, length: 0)
        scene.editor?.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0), replacementRange: everywhere)
        scene.settle()
        XCTAssertEqual(scene.editor?.hasMarkedText(), true)
        scene.model.objectWillChange.send()
        scene.settle()
        XCTAssertEqual(scene.editor?.string, "ni", "an update from the app leaves it alone")
        scene.editor?.insertText("\u{4F60}", replacementRange: everywhere)
        scene.settle()
        XCTAssertEqual(scene.model.text, "\u{4F60}")
    }

    func testEscapeStillReachesThePanel() throws {
        let scene = try TypingScene()
        try scene.type("a")
        scene.editor?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertEqual(scene.window.cancels, 1)
    }

    /// The box by itself: SwiftUI sets `onFocusChange` anew with each update, and on a busy Mac one may still come.
    func testFocusShowsAndGoes() throws {
        let window = TypingScene.Window(contentRect: CGRect(x: 0, y: 0, width: 200, height: 40), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let box = FieldBox(isSecret: false)
        window.contentView = box
        box.show("", look: FieldBox.Look(hint: "Ask", isEnabled: true))
        let field = try XCTUnwrap(box.subviews.lazy.compactMap { $0 as? NSTextField }.first)
        var reports: [Bool] = []
        box.onFocusChange = { reports.append($0) }
        for (count, responder) in [(1, field), (2, nil)] as [(Int, NSResponder?)] {
            window.makeFirstResponder(responder)
            let end = Date(timeIntervalSinceNow: 5)
            while reports.count < count, Date.now < end { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
        }
        XCTAssertEqual(reports, [true, false])
    }

    func testFieldThatIsOffTakesNoTyping() throws {
        let scene = try TypingScene()
        try scene.type("a")
        scene.model.isEnabled = false
        scene.settle()
        XCTAssertFalse(scene.field.isEnabled)
        XCTAssertNil(scene.field.currentEditor())
    }
}

/// The field in a window that is never shown.
@MainActor
private final class TypingScene {
    final class Model: ObservableObject {
        @Published var text = ""
        @Published var isEnabled = true
        var submitted: [String] = []
    }

    final class Window: NSPanel {
        var cancels = 0
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { cancels += 1 }
    }

    struct Content: View {
        @ObservedObject var model: Model

        var body: some View {
            InkTextField(hint: "Ask", text: $model.text, seed: "test") {
                model.submitted.append(model.text)
                model.text = ""
            }
            .disabled(!model.isEnabled)
            .frame(width: 200)
        }
    }

    let model = Model()
    let window = Window(contentRect: CGRect(x: 0, y: 0, width: 200, height: 40), styleMask: [.borderless], backing: .buffered, defer: true)
    let field: NSTextField

    init(appearance: NSAppearance.Name = .aqua) throws {
        func find(_ view: NSView) -> NSTextField? { view as? NSTextField ?? view.subviews.lazy.compactMap(find).first }
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        let content = NSHostingView(rootView: Content(model: model))
        window.contentView = content
        content.layoutSubtreeIfNeeded()
        field = try XCTUnwrap(find(content))
        settle()
    }

    var editor: NSTextView? { field.currentEditor() as? NSTextView }

    func pressReturn() {
        editor?.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        settle()
    }

    func settle() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05)) }

    func type(_ text: String) throws {
        if editor == nil { XCTAssertTrue(window.makeFirstResponder(field)) }
        try XCTUnwrap(editor).insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
        settle()
    }
}

/// The line for the speed.
final class InkSliderTests: XCTestCase {
    @MainActor
    func testItStandsAtStepsAndStaysOnItsLine() {
        func value(_ share: Double) -> Double { InkSlider.value(at: share, of: VoiceStyle.speeds, step: VoiceStyle.speedStep) }
        XCTAssertEqual([-1, 0, 0.5, 1, 7].map(value), [0.8, 0.8, 1.15, 1.5, 1.5])
        XCTAssertEqual(value(0.51), 1.15)
        XCTAssertEqual(value(0.56), 1.2)
    }
}
