import XCTest
@testable import WispCore

final class RetryPolicyTests: XCTestCase {
    func testPassingFailuresAreRetriedTwiceWithAGrowingWait() throws {
        for error in [ClaudeError.overloaded, .rateLimited, .http(500, "x"), .http(503, "x")] {
            let first = try XCTUnwrap(RetryPolicy.wait(beforeRetry: 1, after: error, retryAfter: nil))
            let second = try XCTUnwrap(RetryPolicy.wait(beforeRetry: 2, after: error, retryAfter: nil))
            XCTAssertGreaterThan(second, first)
            XCTAssertNil(RetryPolicy.wait(beforeRetry: 3, after: error, retryAfter: nil))
        }
    }

    func testFailuresThatWouldRepeatAreNotRetried() {
        let lasting: [ClaudeError] = [
            .missingKey, .badKey, .lowCredit, .refused, .emptyReply, .http(400, "x"), .http(404, "x"), .http(413, "x"), .stream("x"),
            .plan(.stopped), .plan(.usageLimit(resetsAt: nil)),
        ]
        for error in lasting {
            XCTAssertNil(RetryPolicy.wait(beforeRetry: 1, after: error, retryAfter: 1), "\(error)")
        }
    }

    func testSpendingLimitIsNotRetriedAlthoughItIsA429() {
        let body = Data(#"{"error":{"type":"rate_limit_error","details":{"error_code":"enforced_spend_limit_reached"}}}"#.utf8)
        let error = ClaudeError.from(status: 429, body: body)
        XCTAssertNil(RetryPolicy.wait(beforeRetry: 1, after: error, retryAfter: nil))
    }

    func testServerDecidesTheWaitUnlessItIsTooLong() {
        XCTAssertEqual(RetryPolicy.wait(beforeRetry: 1, after: .rateLimited, retryAfter: 2), 2)
        XCTAssertNil(RetryPolicy.wait(beforeRetry: 1, after: .rateLimited, retryAfter: 60))
        XCTAssertNil(RetryPolicy.wait(beforeRetry: 1, after: .rateLimited, retryAfter: -1))
        XCTAssertNil(RetryPolicy.wait(beforeRetry: 1, after: .rateLimited, retryAfter: .nan))
    }
}
