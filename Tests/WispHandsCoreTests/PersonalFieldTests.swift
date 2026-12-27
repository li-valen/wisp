import XCTest
@testable import WispHandsCore

final class PersonalFieldTests: XCTestCase {
    func testKnowsPersonalDetailsInFiveLanguages() {
        for name in [
            "Email", "E-Mail-Adresse *", "Your phone (optional)", "Date of birth", "Straße", "Postleitzahl", "Prénom",
            "Code postal", "Correo electrónico", "Teléfono", "电子邮箱", "手机号码",
        ] {
            XCTAssertTrue(PersonalField.isAsked(by: name, isInPage: true), name)
        }
    }

    func testMatchesWholeWordsOnly() {
        for name in ["", "Title", "Capacity", "Search", "Velocity", "Streetwear size", "Comment", "Zipper"] {
            XCTAssertFalse(PersonalField.isAsked(by: name, isInPage: true), name)
        }
    }

    func testANameAloneIsAPersonOnlyInAPage() {
        XCTAssertTrue(PersonalField.isAsked(by: "Name:", isInPage: true))
        XCTAssertFalse(PersonalField.isAsked(by: "Name:", isInPage: false))
        XCTAssertFalse(PersonalField.isAsked(by: "File name", isInPage: true))
    }
}
