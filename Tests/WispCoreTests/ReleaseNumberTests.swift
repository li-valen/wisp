import WispCore
import XCTest

final class ReleaseNumberTests: XCTestCase {
    func testCountsPartByPart() throws {
        let all = try ["0.9.1", "v0.10.0", "0.10.1", "1.0"].map { try XCTUnwrap(ReleaseNumber($0)) }
        XCTAssertEqual(all.sorted(), all)
        XCTAssertEqual(ReleaseNumber("1.0"), ReleaseNumber("v1.0.0"))
        XCTAssertEqual(all[1].description, "0.10.0")
    }

    func testTakesNothingButANumber() {
        for text in ["", "v", "1.0-beta", "1..2", "-1.0", "1.2.3.4.5", "9999999.0", "https://example.com", "１.0"] { XCTAssertNil(ReleaseNumber(text), text) }
        XCTAssertEqual(ReleaseNumber(reply: Data(#"{"tag_name":"v0.11.0","html_url":"https://example.com"}"#.utf8))?.description, "0.11.0")
        for reply in ["", "[]", #"{"tag_name":"v2.0","prerelease":true}"#, #"{"tag_name":"v2.0","draft":true}"#, #"{"tag_name":7}"#] { XCTAssertNil(ReleaseNumber(reply: Data(reply.utf8)), reply) }
    }
}
