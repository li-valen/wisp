import CoreGraphics
import XCTest
@testable import WispHandsCore

final class ScreenTypesTests: XCTestCase {
    /// A Retina screen left of the main one, shown at half its points.
    private let left = ScreenFrame(
        number: 2, pixelWidth: 800, pixelHeight: 500, frame: CGRect(x: -1600, y: -100, width: 1600, height: 1000)
    )

    func testElementNumbersAreReadStrictly() {
        XCTAssertEqual(ElementID(parsing: "e12"), ElementID(12))
        XCTAssertEqual(ElementID(12).description, "e12")
        for text in ["", "e", "e0", "e-1", "e+1", "E12", "12", "e1.5", "e1 ", "e٣", "e99999999999999999999"] {
            XCTAssertNil(ElementID(parsing: text), text)
        }
    }

    func testAPixelIsTheMiddleOfItsPlaceOnTheDesktop() {
        XCTAssertEqual(left.point(of: PicturePixel(x: 0, y: 0, screen: 2)), CGPoint(x: -1599, y: -99))
        XCTAssertEqual(left.point(of: PicturePixel(x: 799, y: 499, screen: 2)), CGPoint(x: -1, y: 899))
    }

    func testAPixelOutsideThePictureIsNowhere() {
        for (x, y) in [(-1, 0), (800, 0), (0, 500), (.nan, 0), (0, .infinity)] as [(Double, Double)] {
            XCTAssertNil(left.point(of: PicturePixel(x: x, y: y, screen: 2)))
        }
        XCTAssertNil(left.point(of: PicturePixel(x: 1, y: 1, screen: 1)), "another screen")
    }

    func testEveryPixelComesBackFromItsPoint() throws {
        for pixel in [(0, 0), (1, 499), (799, 0), (333, 217)].map({ PicturePixel(x: $0, y: $1, screen: 2) }) {
            XCTAssertEqual(left.pixel(of: try XCTUnwrap(left.point(of: pixel))), pixel)
        }
        XCTAssertNil(left.pixel(of: CGPoint(x: 0, y: 0)))
    }

    func testFlippingTwiceGivesTheSamePlace() {
        let rect = CGRect(x: 10, y: 20, width: 300, height: 100)
        let flipped = QuartzSpace.flipped(rect, mainHeight: 900)
        XCTAssertEqual(flipped, CGRect(x: 10, y: 780, width: 300, height: 100))
        XCTAssertEqual(QuartzSpace.flipped(flipped, mainHeight: 900), rect)
        XCTAssertEqual(QuartzSpace.flipped(CGPoint(x: 5, y: 0), mainHeight: 900), CGPoint(x: 5, y: 900))
    }

    func testAPasswordFieldNeverHoldsText() {
        for (role, subrole) in [("AXTextField", "AXSecureTextField"), ("AXSecureTextField", "")] {
            XCTAssertEqual(ElementKind(role: role, subrole: subrole), .password)
            XCTAssertTrue(NodeOutline<FakeNode>(role: role, subrole: subrole).isPassword)
        }
        XCTAssertFalse(ElementKind.password.isText)
        let field = ScreenElement(id: ElementID(1), kind: .password, name: "PIN", value: "1234", frame: .zero)
        XCTAssertEqual(field.name, "")
        XCTAssertNil(field.value)
    }

    func testTheSubroleDecidesTheKindAndPlainTextIsNotListed() {
        XCTAssertEqual(ElementKind(role: "AXTextField", subrole: "AXSearchField"), .search)
        XCTAssertEqual(ElementKind(role: "AXCheckBox", subrole: "AXSwitch"), .switch)
        XCTAssertEqual(ElementKind(role: "AXRadioButton", subrole: ""), .radio)
        XCTAssertNil(ElementKind(role: "AXStaticText", subrole: ""))
        XCTAssertNil(ElementKind(role: "AXGroup", subrole: ""))
    }

    func testAnElementIsCalledByItsFirstNameThatIsNotBlank() {
        XCTAssertEqual(NodeDetails(title: " \n", label: "New\n note ", help: "Makes a note").name, "New note")
        XCTAssertEqual(NodeDetails().name, "")
    }

    /// Titles count mail, so their numbers say nothing. But some chats are called by a number.
    func testWhetherItIsTheSameChatGoesByTheLettersOfTheTitle() {
        func shows(_ one: String, _ other: String) -> Bool {
            FrontApp(name: "Messages", bundleID: "x", window: one).showsSame(as: FrontApp(name: "Messages", bundleID: "x", window: other))
        }
        XCTAssertTrue(shows("Inbox (3)", "Inbox (4)"))
        XCTAssertTrue(shows("Anna", ""), "nothing is known about the other one")
        XCTAssertTrue(shows("+1 (617) 555-0100", "+1 (617) 555-0100"))
        XCTAssertFalse(shows("Anna", "Ben"))
        XCTAssertFalse(shows("Anna", "+1 (617) 555-0100"))
        XCTAssertFalse(shows("+1 (617) 555-0101", "+1 (617) 555-0100"))
    }

    func testARiskQuestionNamesTheButtonAndTheApp() {
        let buying = RiskQuestion(risk: .pay, app: "Safari", name: "Buy")
        XCTAssertEqual(buying.text, "“Buy” in Safari spends money. Go ahead?")
        XCTAssertEqual(RiskQuestion(risk: .send, app: "", name: "Return").text, "“Return” sends this. Go ahead?")
    }

    func testAskingIsOnUnlessTurnedOff() {
        XCTAssertTrue(HandsSettings().askBeforeRisky)
        XCTAssertFalse(HandsSettings(askBeforeRisky: false).askBeforeRisky)
    }
}
