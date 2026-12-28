import XCTest
@testable import WispDoor

/// Numbers that another program has written.
final class DoorNumberTests: DoorTestCase {
    func testNobodyCanAskForATimeThatWispCannotCountTo() throws {
        func wait(_ number: String) throws -> Duration? {
            let line = #"{"id":1,"wish":{"status":{}},"sender":{"name":"x"},"patience":\#(number)}"#
            return try JSONDecoder().decode(DoorCall.self, from: Data(line.utf8)).wait
        }
        XCTAssertEqual(try wait("50"), .seconds(50))
        XCTAssertEqual(try wait("0.25"), .milliseconds(250))
        XCTAssertEqual(try wait("1e300"), .seconds(600))
        XCTAssertEqual(try wait("-3"), .zero)
        XCTAssertNil(try wait("null"), "As long as it takes")
        XCTAssertThrowsError(try wait("1e999"), "That is no number, and so no call")
        XCTAssertEqual(DoorCall(id: 1, wish: .status, sender: sender, patience: .infinity).wait, .zero)
        XCTAssertEqual(DoorCall(id: 1, wish: .status, sender: sender, patience: .nan).wait, .zero)
    }
}
