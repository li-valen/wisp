import CoreGraphics
import WispCore
import WispHandsCore
import XCTest

/// Whether a step of a guide was done. "Done" by mistake is the worst that can happen: the person would be led on past something that they have not done.
final class StepProofTests: XCTestCase {
    private typealias Entry = (ElementKind, String, y: Double)

    private static let app = FrontApp(name: "Pages", bundleID: "com.apple.Pages", window: "Essay", pid: 7)
    private static let other = FrontApp(name: "Mail", bundleID: "com.apple.mail", window: "Inbox", pid: 8)
    private let save = NamedControl(.button, "Save")
    private let toolbar: [Entry] = [(.button, "Save", 100), (.button, "Share", 140), (.field, "Name", 180)]

    private func frame(_ y: Double) -> CGRect { CGRect(x: 100, y: y, width: 80, height: 20) }
    private func on(_ y: Double) -> CGPoint { CGPoint(x: 140, y: y + 10) }

    private func element(_ kind: ElementKind, _ name: String, _ y: Double, value: String? = nil, states: Set<ElementState> = [], isOnTop: Bool = false) -> ScreenElement {
        ScreenElement(id: ElementID(Int(y)), kind: kind, name: name, value: value, states: states, frame: frame(y), isOnTop: isOnTop)
    }

    private func list(_ entries: [Entry], and more: [ScreenElement] = [], app: FrontApp? = app, isCut: Bool = false) -> ElementList {
        ElementList(app: app, elements: entries.map { element($0.0, $0.1, $0.y) } + more, isCut: isCut)
    }

    private func window(_ title: String) -> FrontApp { FrontApp(name: "Pages", bundleID: "com.apple.Pages", window: title, pid: 7) }

    private func click(_ y: Double, count: Int = 1, isRight: Bool = false) -> StepProof.Sign { .click(at: on(y), count: count, isRight: isRight) }

    private func step(_ ends: [GuideEnd], _ control: NamedControl? = nil, place: CGRect? = nil, before: ElementList? = nil) -> StepProof.Step {
        .init(ends: ends, control: control ?? (place == nil ? save : nil), place: place, before: before ?? list(toolbar))
    }

    // MARK: - Clicks

    func testAClickInTheControlIsAlwaysEnough() {
        XCTAssertEqual(StepProof.of(step([.click]), after: [click(100)], now: nil), .done, "Nobody has to look first")
        XCTAssertEqual(StepProof.of(step([.click]), after: [click(100)], now: list(toolbar)), .done, "Many tools change nothing that can be read")
        XCTAssertEqual(StepProof.of(step([.click]), after: [click(140), click(100)], now: list(toolbar)), .done)
        XCTAssertEqual(StepProof.of(step([.click]), after: [.click(at: CGPoint(x: 97, y: 97), count: 1, isRight: false)], now: nil), .done, "4 points around it")
    }

    func testAClickBesideItIsNotOne() {
        XCTAssertEqual(StepProof.of(step([.click]), after: [click(140)], now: list(toolbar)), .notYet)
        XCTAssertEqual(StepProof.of(step([.click]), after: [click(140)], now: nil), .unknown)
        XCTAssertEqual(StepProof.of(step([.click]), after: [.click(at: CGPoint(x: 90, y: 100), count: 1, isRight: false)], now: list(toolbar)), .notYet)
    }

    func testEachKindOfClick() {
        for (end, sign, expected) in [
            (GuideEnd.double, click(100, count: 2), StepProof.done), (.double, click(100), .notYet), (.right, click(100, isRight: true), .done), (.right, click(100), .notYet),
            (.click, click(100, isRight: true), .notYet), (.click, click(100, count: 2), .done), (.said, click(100), .notYet), (.hand, click(100), .notYet),
        ] { XCTAssertEqual(StepProof.of(step([end]), after: [sign], now: list(toolbar)), expected, "\(end) \(sign)") }
    }

    func testWithoutAControlThePlaceCounts() {
        XCTAssertEqual(StepProof.of(step([.click], place: frame(300)), after: [click(300)], now: nil), .done)
        XCTAssertEqual(StepProof.of(step([.click], place: frame(300)), after: [click(100)], now: list(toolbar)), .unknown, "Nothing says whether it is still there")
        XCTAssertEqual(StepProof.of(.init(ends: [.click], control: nil, place: nil, before: list([])), after: [click(100)], now: nil), .unknown)
    }

    /// Claude's ring is a few points off, and the button beside it is another one.
    func testTheControlCountsBeforeItsPlace() {
        XCTAssertEqual(StepProof.of(.init(ends: [.click], control: save, place: frame(130), before: list(toolbar)), after: [click(140)], now: list(toolbar)), .notYet)
    }

    func testTwoWithOneNameGoByThePlace() {
        let twins: [Entry] = [(.button, "Save", 100), (.button, "Save", 200)]
        let step = StepProof.Step(ends: [.click], control: save, place: frame(200), before: list(twins))
        XCTAssertEqual(StepProof.of(step, after: [click(200)], now: list(twins)), .done)
        XCTAssertNotEqual(StepProof.of(step, after: [click(100)], now: list(twins)), .done)
    }

    func testAClickOnWhatLiesOverItIsNotOne() {
        let sheet = element(.button, "Cancel", 100, isOnTop: true)
        let before = list([(.button, "Save", 100)], and: [sheet])
        XCTAssertNotEqual(StepProof.of(step([.click], before: before), after: [click(100)], now: before), .done)
    }

    func testADimmedOneDoesNothing() {
        let dimmed = list([(.button, "Share", 140)], and: [element(.button, "Save", 100, states: [.dimmed])])
        XCTAssertNotEqual(StepProof.of(step([.click], before: dimmed), after: [click(100)], now: dimmed), .done)
        XCTAssertNotEqual(StepProof.of(step([.click], before: dimmed), after: [click(100)], now: nil), .done)
        XCTAssertEqual(StepProof.of(step([.click], before: dimmed), after: [click(100)], now: list([(.button, "Share", 140)])), .done, "It is gone, so it did something")
    }

    /// Pressed on the menu, pulled down and let go on the item.
    func testAnItemCanBeChosenInOnePull() {
        let menu = list([], and: [element(.item, "Export To", 200, isOnTop: true)])
        let step = StepProof.Step(ends: [.click], control: NamedControl(.item, "Export To"), place: nil, before: menu)
        XCTAssertEqual(StepProof.of(step, after: [.drag(from: on(20), to: on(200))], now: nil), .done)
        XCTAssertNotEqual(StepProof.of(self.step([.click]), after: [.drag(from: on(20), to: on(100))], now: nil), .done, "A button wants a click")
    }

    // MARK: - What can be seen

    func testSomethingThatHasComeIsEnoughWithoutAClick() {
        let menu = list(toolbar, and: [element(.item, "Export To…", 200, isOnTop: true)])
        XCTAssertEqual(StepProof.of(step([.click, .see("Export To")]), after: [], now: menu), .done, "They have used a key")
        XCTAssertEqual(StepProof.of(step([.see("Export To")]), after: [], now: list(toolbar)), .notYet)
        XCTAssertEqual(StepProof.of(step([.see("Export To")]), after: [], now: nil), .unknown)
    }

    func testWhatWasThereBeforeProvesNothing() {
        let before = list(toolbar, and: [element(.item, "Export", 200)])
        XCTAssertNotEqual(StepProof.of(step([.see("Export")], before: before), after: [], now: before), .done)
        XCTAssertNotEqual(StepProof.of(step([.gone("Export")]), after: [], now: list(toolbar)), .done)
    }

    func testAWindowCanComeAndGo() {
        XCTAssertEqual(StepProof.of(step([.see("Export Your Document")]), after: [], now: list(toolbar, app: window("Export Your Document"))), .done)
        XCTAssertEqual(StepProof.of(step([.see("Export")]), after: [], now: list(toolbar, app: window("Export Your Document"))), .done)
        XCTAssertNotEqual(StepProof.of(step([.see("Port")]), after: [], now: list(toolbar, app: window("Export Your Document"))), .done, "Whole words only")
        XCTAssertEqual(StepProof.of(step([.gone("Essay")]), after: [], now: list(toolbar, app: window("Untitled"))), .done)
        XCTAssertEqual(StepProof.of(step([.see("Mail")]), after: [], now: list([], app: Self.other)), .done, "An app that they were to open")
    }

    /// Claude calls a pop-up button by what is chosen in it.
    func testWhatIsChosenInAPopUpButtonCanComeAndGo() {
        func reason(_ value: String) -> ElementList { list(toolbar, and: [element(.popup, "Reason", 220, value: value)]) }
        let before = reason("Choose a reason")
        XCTAssertEqual(StepProof.of(step([.gone("Choose a reason")], before: before), after: [], now: reason("Too big")), .done)
        XCTAssertEqual(StepProof.of(step([.see("Too big")], before: before), after: [], now: reason("Too big")), .done)
        XCTAssertNotEqual(StepProof.of(step([.gone("Choose a reason")], before: before), after: [click(220)], now: before), .done)
        XCTAssertNotEqual(StepProof.of(step([.see("Anna")]), after: [], now: filled("Anna")), .done, "What they type is not looked at")
    }

    func testTwoThatHaveComeAreThereAsWell() {
        XCTAssertEqual(StepProof.of(step([.see("Edit")]), after: [], now: list(toolbar + [(.button, "Edit", 200), (.button, "Edit", 240)])), .done)
    }

    /// The first list may have left it out, so it is not certain that it is new.
    func testAfterACutListOnlyWhatLiesOnTopIsNew() {
        let before = list(toolbar, isCut: true)
        XCTAssertNotEqual(StepProof.of(step([.see("Export")], before: before), after: [], now: list(toolbar + [(.button, "Export", 200)])), .done)
        XCTAssertEqual(StepProof.of(step([.see("Export")], before: before), after: [], now: list(toolbar, and: [element(.item, "Export", 200, isOnTop: true)])), .done)
    }

    func testGoneOnlyCountsIfAllOfItWasRead() {
        XCTAssertEqual(StepProof.of(step([.gone("Share")]), after: [], now: list([(.button, "Save", 100)])), .done)
        XCTAssertNotEqual(StepProof.of(step([.gone("Share")]), after: [], now: list([(.button, "Save", 100)], isCut: true)), .done)
        XCTAssertNotEqual(StepProof.of(step([.gone("Share")]), after: [], now: list([])), .done, "The app has said nothing")
        XCTAssertNotEqual(StepProof.of(step([.gone("Share")]), after: [], now: list([(.button, "Send", 100)], app: Self.other)), .done, "They only look at something else")
        XCTAssertNotEqual(StepProof.of(step([.gone("Share")]), after: [.scroll], now: list([(.button, "Save", 100)])), .done, "It was scrolled away")
    }

    // MARK: - Typing

    private let nameField = NamedControl(.field, "Name")
    private func filled(_ text: String?) -> ElementList { list([(.button, "Save", 100)], and: [element(.field, "Name", 180, value: text)]) }
    private let rested: [StepProof.Sign] = [.rest(.milliseconds(1500))]

    func testAFieldIsDoneOnceTheyAreDoneWithIt() {
        XCTAssertEqual(StepProof.of(step([.type], nameField), after: [.leftField], now: filled("Anna")), .done)
        XCTAssertEqual(StepProof.of(step([.type], nameField), after: rested, now: filled("Anna")), .done)
        XCTAssertEqual(StepProof.of(step([.type], nameField), after: [.rest(.milliseconds(700))], now: filled("Ann")), .notYet)
        XCTAssertEqual(StepProof.of(step([.type], nameField), after: [], now: filled("Ann")), .notYet)
        XCTAssertEqual(StepProof.of(step([.type], nameField), after: [.leftField], now: nil), .unknown)
    }

    func testAnEmptyFieldAndOneAsBeforeAreNot() {
        XCTAssertEqual(StepProof.of(step([.type], nameField, before: filled("Untitled")), after: rested, now: filled(nil)), .notYet, "They have only cleared it so far")
        XCTAssertEqual(StepProof.of(step([.type], nameField, before: filled("Untitled")), after: [click(180)] + rested, now: filled("Untitled")), .notYet)
        XCTAssertEqual(StepProof.of(step([.type], nameField), after: rested, now: filled("   ")), .notYet)
    }

    /// Nothing is ever known about what is in it.
    func testAPasswordFieldOnlyHasToBeLeft() {
        let login = list([(.button, "Log in", 100)], and: [element(.password, "Password", 180)])
        let step = StepProof.Step(ends: [.type], control: nil, place: frame(180), before: login)
        XCTAssertEqual(StepProof.of(step, after: [.leftField], now: login), .done)
        XCTAssertEqual(StepProof.of(step, after: rested, now: login), .notYet)
    }

    // MARK: - Somewhere else

    func testSomewhereElseInTheSameApp() {
        let settings = list([(.button, "Print", 100), (.button, "Cancel", 140)])
        XCTAssertEqual(StepProof.of(step([.click]), after: [click(140)], now: settings), .elsewhere)
        XCTAssertEqual(StepProof.of(step([.click]), after: [click(140), .rest(.seconds(2))], now: settings), .elsewhere)
        XCTAssertEqual(StepProof.of(step([.type], nameField), after: [.leftField], now: settings), .elsewhere, "Return has handed it in, and nobody can say what was in it")
    }

    /// Each of these only looks like it, and Claude would be asked for nothing.
    func testNotSureThatTheyAreSomewhereElse() {
        let settings: [Entry] = [(.button, "Print", 100), (.button, "Cancel", 140)]
        XCTAssertEqual(StepProof.of(step([.click]), after: [], now: list(settings)), .unknown, "They have done nothing")
        XCTAssertEqual(StepProof.of(step([.click]), after: [click(140), .scroll], now: list(settings)), .unknown, "It was scrolled away")
        XCTAssertEqual(StepProof.of(step([.click]), after: [click(140)], now: list(settings, isCut: true)), .unknown, "The list may have left it out")
        XCTAssertEqual(StepProof.of(step([.click]), after: [click(140)], now: list([])), .unknown, "The app has said nothing")
        XCTAssertEqual(StepProof.of(step([.click]), after: [click(140)], now: list(settings, app: Self.other)), .unknown, "They use another app, and come back")
    }

    // MARK: - With the hand

    func testOnlyAPictureTellsWhatAHandHasDone() {
        let canvas = step([.hand], place: CGRect(x: 0, y: 0, width: 500, height: 500))
        let drag = StepProof.Sign.drag(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 90, y: 90)), far = StepProof.Sign.drag(from: CGPoint(x: 900, y: 10), to: CGPoint(x: 950, y: 90))
        XCTAssertNotEqual(StepProof.of(canvas, after: [drag], now: list(toolbar)), .done)
        XCTAssertTrue(StepProof.needsPicture(canvas, after: [drag]))
        XCTAssertTrue(StepProof.needsPicture(canvas, after: [drag, .rest(.seconds(1))]))
        XCTAssertTrue(StepProof.needsPicture(canvas, after: [click(100)]), "A blade cuts with a click")
        XCTAssertFalse(StepProof.needsPicture(canvas, after: [far]), "Somewhere else")
        XCTAssertFalse(StepProof.needsPicture(canvas, after: [.scroll, .rest(.seconds(1))]))
        XCTAssertFalse(StepProof.needsPicture(step([.click]), after: [drag]))
        XCTAssertTrue(StepProof.needsPicture(.init(ends: [.hand], control: nil, place: nil, before: list([])), after: [far]), "Nobody knows where it is, so anywhere counts")
    }
}
