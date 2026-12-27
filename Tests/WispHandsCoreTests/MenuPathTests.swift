import XCTest
@testable import WispHandsCore

final class MenuPathTests: XCTestCase {
    private let file = ["New", "Open…", "", "Save", "Save As…", "Undo Typing", "Export as PDF...", "Close  Window"]

    func testCaseDotsAndSpacesDoNotMatter() {
        XCTAssertEqual(MenuPath.index(of: "save", in: file), 3)
        XCTAssertEqual(MenuPath.index(of: "Open", in: file), 1)
        XCTAssertEqual(MenuPath.index(of: "Open...", in: file), 1)
        XCTAssertEqual(MenuPath.index(of: "Save As …", in: file), 4)
        XCTAssertEqual(MenuPath.index(of: "Export as PDF…", in: file), 6)
        XCTAssertEqual(MenuPath.index(of: " Close Window ", in: file), 7)
    }

    func testABeginningIsEnoughIfOnlyOneFits() {
        XCTAssertEqual(MenuPath.index(of: "Undo", in: file), 5)
        XCTAssertNil(MenuPath.index(of: "Sav", in: file), "Save and Save As")
        XCTAssertEqual(MenuPath.index(of: "Save", in: ["Save As…", "Save"]), 1, "the same title comes first")
    }

    func testNothingFitsAnEmptyOrUnknownTitle() {
        for title in ["", " ", "…", "Print", "Typing"] { XCTAssertNil(MenuPath.index(of: title, in: file), title) }
    }
}
