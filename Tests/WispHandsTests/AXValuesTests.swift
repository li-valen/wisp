import ApplicationServices
import WispHandsCore
import XCTest
@testable import WispHands

/// Only the reading of answers. Nothing here asks another app or needs a permission.
final class AXValuesTests: XCTestCase {
    private func wrapped<Value>(_ type: AXValueType, _ value: Value) throws -> AXValue {
        try withUnsafePointer(to: value) { try XCTUnwrap(AXValueCreate(type, $0)) }
    }

    func testAnAttributeTheElementLacksIsNil() throws {
        let values = [
            "Save" as NSString, try wrapped(.axError, AXError.attributeUnsupported.rawValue), NSNull(),
        ] as [AnyObject]
        let read = try AXValues.present(in: values, count: 3)
        XCTAssertEqual(AXValues.text(read[0]), "Save")
        XCTAssertNil(read[1])
        XCTAssertNil(read[2])
    }

    func testAShortAnswerIsAnError() {
        XCTAssertThrowsError(try AXValues.present(in: [], count: 1))
        XCTAssertThrowsError(try AXValues.present(in: nil, count: 1))
    }

    func testReadsTextFromEveryUsualType() {
        XCTAssertEqual(AXValues.text(NSAttributedString(string: "Bold")), "Bold")
        XCTAssertEqual(AXValues.text(NSNumber(value: 1)), "1")
        XCTAssertNil(AXValues.text(nil))
        XCTAssertNil(AXValues.text([1] as NSArray))
    }

    /// Seen in Chrome 159: a page with six children said that it had no visible rows, and so did everything in it. Whoever looks for a page
    /// has to see them. The list of controls must not: it would go through all of the page and lose the tabs, which come after it.
    func testOnlyWhoeverLooksForAPageGoesIntoAnElementThatNamesNoRows() {
        let (one, two) = (AXUIElementCreateApplication(1), AXUIElementCreateApplication(2)), none = [AXUIElement]() as CFArray
        XCTAssertEqual(AXValues.pageChildren(visibleRows: none, all: [one, two] as CFArray), [one, two])
        XCTAssertEqual(AXValues.children(visibleRows: none, all: [one, two] as CFArray), [])
        for children in [AXValues.pageChildren, AXValues.children] {
            XCTAssertEqual(children(nil, [one] as CFArray), [one])
            XCTAssertEqual(children([two] as CFArray, [one, two] as CFArray), [two])
        }
    }

    func testAFrameNeedsAPlaceAndASize() throws {
        let origin = try wrapped(.cgPoint, CGPoint(x: -5, y: 7))
        let size = try wrapped(.cgSize, CGSize(width: 30, height: 40))
        XCTAssertEqual(AXValues.frame(position: origin, size: size), CGRect(x: -5, y: 7, width: 30, height: 40))
        XCTAssertNil(AXValues.frame(position: origin, size: nil))
        XCTAssertNil(AXValues.frame(position: size, size: origin))
    }

    func testErrorsKeepTheirMeaning() {
        XCTAssertNoThrow(try AXHandle.check(.success))
        let expected: [(AXError, AccessError)] = [
            (.invalidUIElement, .gone), (.cannotComplete, .busy), (.apiDisabled, .notAllowed),
            (.actionUnsupported, .unsupported), (.failure, .other(code: AXError.failure.rawValue)),
        ]
        for (error, meaning) in expected {
            XCTAssertThrowsError(try AXHandle.check(error)) { XCTAssertEqual($0 as? AccessError, meaning) }
        }
    }
}
