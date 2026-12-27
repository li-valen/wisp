import XCTest
@testable import WispVisuals

func assertEqual(_ first: Spot?, _ second: Spot, accuracy: Double = 1e-9, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
    guard let first else { return XCTFail("no spot. \(message)", file: file, line: line) }
    XCTAssertEqual(first.x, second.x, accuracy: accuracy, message, file: file, line: line)
    XCTAssertEqual(first.y, second.y, accuracy: accuracy, message, file: file, line: line)
}
