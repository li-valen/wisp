import XCTest
@testable import WispCore

final class KeyCheckRequestTests: XCTestCase {
    func testItAsksAnthropicForAListAndSendsNothingElse() throws {
        let request = try ClaudeRequestBuilder.keyCheck(apiKey: " sk-ant-test\n")
        XCTAssertEqual(request.url?.absoluteString, "https://api.anthropic.com/v1/models?limit=1")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.allHTTPHeaderFields, ["x-api-key": "sk-ant-test", "anthropic-version": "2026-10-21"])
        XCTAssertNil(request.httpBody)
        XCTAssertLessThanOrEqual(request.timeoutInterval, 5, "somebody is waiting")
    }

    func testAKeyThatCannotBeSentIsNoRequest() {
        XCTAssertThrowsError(try ClaudeRequestBuilder.keyCheck(apiKey: "sk-ant-a\r\nx: y")) { XCTAssertEqual($0 as? ClaudeError, .badKey) }
        XCTAssertThrowsError(try ClaudeRequestBuilder.keyCheck(apiKey: " ")) { XCTAssertEqual($0 as? ClaudeError, .missingKey) }
    }
}
