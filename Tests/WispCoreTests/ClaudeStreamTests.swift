import Foundation
import XCTest
@testable import WispCore

final class ClaudeStreamTests: XCTestCase {
    // MARK: Stream lines

    func testTextDeltaBecomesText() {
        let line = #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hel\"lo\n"}}"#
        XCTAssertEqual(ClaudeStreamParser.parse(line: line), .text("Hel\"lo\n"))
    }

    func testSpaceAfterTheColonIsOptionalAndCarriageReturnIsTolerated() {
        let line = "data:" + #"{"type":"content_block_delta","delta":{"type":"text_delta","text":"a"}}"# + "\r"
        XCTAssertEqual(ClaudeStreamParser.parse(line: line), .text("a"))
    }

    func testUnknownFieldsAreTolerated() {
        let line = #"data: {"type":"content_block_delta","new":[1],"delta":{"type":"text_delta","text":"a","x":{"y":null}}}"#
        XCTAssertEqual(ClaudeStreamParser.parse(line: line), .text("a"))
    }

    func testStopReasonsAreReported() {
        for reason in ["end_turn", "max_tokens", "refusal"] {
            let line = #"data: {"type":"message_delta","delta":{"stop_reason":"\#(reason)"},"usage":{"output_tokens":12}}"#
            XCTAssertEqual(ClaudeStreamParser.parse(line: line), .stop(reason: reason))
        }
    }

    func testErrorEventIsReported() {
        let line = #"data: {"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#
        XCTAssertEqual(
            ClaudeStreamParser.parse(line: line),
            .error(type: "overloaded_error", message: "Overloaded")
        )
    }

    func testErrorEventWithoutDetailsIsStillAnError() {
        guard case .error = ClaudeStreamParser.parse(line: #"data: {"type":"error"}"#) else {
            return XCTFail("An error event must never be ignored")
        }
    }

    func testLinesThatCarryNoAnswerAreIgnored() {
        let lines = [
            "",
            "event: content_block_delta",
            ": keep-alive",
            "data:",
            #"data: {"type":"ping"}"#,
            #"data: {"type":"message_start","message":{"id":"msg_1","stop_reason":null}}"#,
            #"data: {"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#,
            #"data: {"type":"content_block_start","index":1,"content_block":{"type":"fallback","from":{"model":"a"},"to":{"model":"b"}}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"thinking_delta","thinking":"hm"}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"signature_delta","signature":"s"}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":""}}"#,
            #"data: {"type":"content_block_delta","index":0,"delta":"a new shape"}"#,
            #"data: {"type":"content_block_stop","index":0}"#,
            #"data: {"type":"message_delta","delta":{"stop_reason":null}}"#,
            #"data: {"type":"message_stop"}"#,
            #"data: {"type":"something_new","value":1}"#,
        ]
        for line in lines {
            XCTAssertEqual(ClaudeStreamParser.parse(line: line), .ignored, line)
        }
    }

    func testDamagedDataIsAnErrorThatDoesNotRepeatTheContent() {
        let line = #"data: {"type":"content_block_delta","delta":{"type":"text_delta","text":"private wo"#
        guard case let .error(_, message) = ClaudeStreamParser.parse(line: line) else {
            return XCTFail("Damaged data must not be dropped silently")
        }
        XCTAssertFalse(message.contains("private"))
    }

    func testWholeStreamGivesTheTextThenTheStop() {
        let stream = """
        event: message_start
        data: {"type":"message_start","message":{"id":"msg_1","type":"message"}}

        event: content_block_delta
        data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Click "}}

        event: content_block_delta
        data: {"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Save."}}

        event: message_delta
        data: {"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":4}}

        event: message_stop
        data: {"type":"message_stop"}
        """
        let events = stream.components(separatedBy: "\n")
            .map(ClaudeStreamParser.parse(line:))
            .filter { $0 != .ignored }
        XCTAssertEqual(events, [.text("Click "), .text("Save."), .stop(reason: "end_turn")])
    }

    // MARK: HTTP errors

    func testLowCreditArrivesAsA400() {
        let body = errorBody(
            type: "invalid_request_error",
            message: "Your credit balance is too low to access the Anthropic API. Please go to Plans & Billing."
        )
        XCTAssertEqual(ClaudeError.from(status: 400, body: body), .lowCredit)
    }

    func testBillingErrorIsLowCredit() {
        let body = errorBody(type: "billing_error", message: "Payment problem")
        XCTAssertEqual(ClaudeError.from(status: 402, body: body), .lowCredit)
        XCTAssertEqual(ClaudeError.from(status: 402, body: Data()), .lowCredit)
    }

    func testOther400KeepsItsMessage() {
        let body = errorBody(type: "invalid_request_error", message: "max_tokens: Field required")
        XCTAssertEqual(ClaudeError.from(status: 400, body: body), .http(400, "max_tokens: Field required"))
    }

    func testStatusesMapWithAndWithoutABody() {
        let cases: [(Int, String, ClaudeError)] = [
            (401, "authentication_error", .badKey),
            (429, "rate_limit_error", .rateLimited),
            (529, "overloaded_error", .overloaded),
        ]
        for (status, type, expected) in cases {
            let body = errorBody(type: type, message: "Details")
            XCTAssertEqual(ClaudeError.from(status: status, body: body), expected)
            XCTAssertEqual(ClaudeError.from(status: status, body: Data()), expected)
        }
    }

    func testMonthlySpendCapIsABillingProblemNotARateLimit() {
        let body = Data(#"""
        {"type":"error","error":{"type":"rate_limit_error","message":"Limit reached",
        "details":{"error_code":"enforced_spend_limit_reached"}},"request_id":"req_1"}
        """#.utf8)
        XCTAssertEqual(ClaudeError.from(status: 429, body: body), .lowCredit)
    }

    func testForbiddenIsNotReportedAsABadKey() {
        let body = errorBody(type: "permission_error", message: "Not allowed in this region")
        XCTAssertEqual(ClaudeError.from(status: 403, body: body), .http(403, "Not allowed in this region"))
    }

    func testUnreadableBodyIsNotShownToTheUser() {
        let error = ClaudeError.from(status: 502, body: Data("<html>Bad gateway</html>".utf8))
        guard case let .http(status, message) = error else {
            return XCTFail("Expected an HTTP error, got \(error)")
        }
        XCTAssertEqual(status, 502)
        XCTAssertFalse(message.isEmpty)
        XCTAssertFalse(message.contains("<"))
    }

    func testLongServerMessagesAreShortened() {
        let body = errorBody(type: "api_error", message: String(repeating: "a", count: 5_000))
        guard case let .http(_, message) = ClaudeError.from(status: 500, body: body) else {
            return XCTFail("Expected an HTTP error")
        }
        XCTAssertLessThanOrEqual(message.count, 301)
    }

    // MARK: Stream events that end the reply

    func testRefusalMapsToRefused() {
        let line = #"data: {"type":"message_delta","delta":{"stop_reason":"refusal","stop_details":{"category":null}}}"#
        XCTAssertEqual(ClaudeError.from(event: ClaudeStreamParser.parse(line: line)), .refused)
    }

    func testStreamErrorsMapLikeHTTPErrors() {
        let cases: [(String, ClaudeError)] = [
            ("overloaded_error", .overloaded),
            ("rate_limit_error", .rateLimited),
            ("authentication_error", .badKey),
            ("billing_error", .lowCredit),
            ("api_error", .stream("Something broke")),
        ]
        for (type, expected) in cases {
            let event = StreamEvent.error(type: type, message: "Something broke")
            XCTAssertEqual(ClaudeError.from(event: event), expected)
        }
    }

    func testOrdinaryEventsAreNotErrors() {
        for event in [StreamEvent.text("a"), .stop(reason: "end_turn"), .ignored] {
            XCTAssertNil(ClaudeError.from(event: event))
        }
    }

    /// The words are all there, but the last line may be half a step, which must not run.
    func testAnAnswerThatGotTooLongIsToldApart() {
        for reason in ["max_tokens", "model_context_window_exceeded"] {
            XCTAssertEqual(ClaudeError.from(event: .stop(reason: reason)), .cutOff)
        }
        XCTAssertEqual(ClaudeError.from(plan: .cutOff), .cutOff)
        XCTAssertNil(RetryPolicy.wait(beforeRetry: 1, after: .cutOff, retryAfter: nil))
    }

    // MARK: Failures of the Claude plan

    func testPlanFailuresBecomeTheSharedOnesWhereThereIsOne() {
        let cases: [(PlanError, ClaudeError)] = [
            (.overloaded, .overloaded), (.refused, .refused), (.emptyReply, .emptyReply), (.other("x"), .stream("x")),
            (.timedOut, .stream("Claude took too long to answer.")),
        ]
        for (plan, shared) in cases {
            XCTAssertEqual(ClaudeError.from(plan: plan), shared)
        }
    }

    func testPlanFailuresOfTheirOwnKeepTheirWording() {
        let reset = Date(timeIntervalSince1970: 4_102_444_800)
        for plan in [PlanError.missingCLI, .signedOut, .billsAPIKey, .usageLimit(resetsAt: reset), .stopped] {
            XCTAssertEqual(ClaudeError.from(plan: plan), .plan(plan))
            XCTAssertEqual(ClaudeError.from(plan: plan).localizedDescription, plan.localizedDescription)
        }
    }

    // MARK: Wording

    func testEveryErrorHasItsOwnReadableDescription() {
        let errors: [ClaudeError] = [
            .missingKey, .badKey, .lowCredit, .rateLimited, .overloaded, .refused, .emptyReply,
            .http(500, "Server trouble"), .stream("Connection lost"),
            .plan(.missingCLI), .plan(.signedOut), .plan(.billsAPIKey), .plan(.usageLimit(resetsAt: nil)), .plan(.stopped),
        ]
        let descriptions = errors.compactMap(\.errorDescription)
        XCTAssertEqual(Set(descriptions).count, errors.count)
        XCTAssertTrue(ClaudeError.http(500, "Server trouble").localizedDescription.contains("Server trouble"))
        XCTAssertTrue(ClaudeError.stream("Connection lost").localizedDescription.contains("Connection lost"))
    }

    // MARK: Helpers

    private func errorBody(type: String, message: String) -> Data {
        Data(#"{"type":"error","error":{"type":"\#(type)","message":"\#(message)"},"request_id":"req_1"}"#.utf8)
    }
}
