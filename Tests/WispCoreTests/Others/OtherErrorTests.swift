import XCTest
@testable import WispCore

/// The wordings are made up after what such servers write. Only their codes are documented.
final class OtherErrorTests: XCTestCase {
    private func reason(_ status: Int, _ body: String = "") -> OtherError.Reason { .from(status: status, body: Data(body.utf8)) }
    private func said(_ status: Int, _ message: String) -> OtherError.Reason { reason(status, #"{"error":{"message":"\#(message)"}}"#) }

    func testTheKey() {
        XCTAssertEqual(reason(401), .badKey)
        XCTAssertEqual(said(400, "API key not valid. Please pass a valid API key."), .badKey)
        XCTAssertEqual(reason(400, #"[{"error":{"code":400,"message":"API key not valid.","status":"INVALID_ARGUMENT"}}]"#), .badKey, "wrapped in a list")
        XCTAssertEqual(said(403, "Your API key was reported as leaked."), .badKey)
    }

    func testMoney() {
        XCTAssertEqual(reason(402), .noCredit)
        for code in ["credit_balance_exhausted", "project_spend_limit_exceeded", "insufficient_quota"] {
            XCTAssertEqual(reason(429, #"{"error":{"code":"\#(code)","message":"x"}}"#), .noCredit, code)
        }
        XCTAssertEqual(reason(429, #"{"error":{"type":"insufficient_quota","code":null}}"#), .noCredit)
        XCTAssertEqual(reason(429, "{}"), .rateLimited)
    }

    func testPictures() {
        XCTAssertEqual(said(404, "No endpoints found that support image input"), .noPictures)
        XCTAssertEqual(said(400, "Model does not support images."), .noPictures)
        XCTAssertEqual(said(400, "Invalid content type. image_url is only supported by certain models."), .noPictures)
        XCTAssertEqual(reason(500, #"{"error":"image input is not supported"}"#), .noPictures)
        XCTAssertNotEqual(said(400, "The image is too large"), .noPictures)
        XCTAssertNotEqual(said(400, "Your picture format is not supported: image/tiff"), .noPictures)
    }

    func testTheModel() {
        XCTAssertEqual(reason(404, #"{"error":{"code":"model_not_found","message":"The model x does not exist"}}"#), .unknownModel)
        XCTAssertEqual(said(404, "model 'x' not found"), .unknownModel)
        XCTAssertEqual(said(400, "x is not a valid model ID"), .unknownModel)
        XCTAssertEqual(reason(404, "<html>"), .nothingThere)
    }

    func testTooLong() {
        XCTAssertEqual(reason(400, #"{"error":{"code":"context_length_exceeded","message":"x"}}"#), .tooLong)
        XCTAssertEqual(reason(413), .tooLong)
        XCTAssertEqual(said(400, "This model's maximum context length is 4096 tokens"), .tooLong)
    }

    func testTheRest() {
        XCTAssertEqual(reason(503), .overloaded)
        XCTAssertEqual(reason(302), .redirected)
        XCTAssertEqual(said(400, "Bad thing"), .http(400, "Bad thing"))
        XCTAssertEqual(reason(500), .http(500, "The server gave no details."))
        if case let .http(_, message) = said(400, String(repeating: "a", count: 1_000)) { XCTAssertLessThan(message.count, 310) } else { XCTFail() }
    }

    func testItIsTreatedLikeTheSameFailureOfClaude() {
        func like(_ reason: OtherError.Reason) -> ClaudeError { ClaudeError.other(OtherError(reason, provider: .openAI)).alike }
        XCTAssertEqual(like(.refused), .refused)
        XCTAssertEqual(like(.cutOff), .cutOff)
        XCTAssertEqual(like(.emptyReply), .emptyReply)
        XCTAssertEqual(like(.badKey), .badKey)
        XCTAssertEqual(like(.noPictures), .other(OtherError(.noPictures, provider: .openAI)))
        XCTAssertEqual(ClaudeError.lowCredit.alike, .lowCredit)
    }

    func testOnlyWhatPassesIsTriedAgain() {
        func wait(_ reason: OtherError.Reason) -> TimeInterval? { RetryPolicy.wait(beforeRetry: 1, after: .other(OtherError(reason, provider: .openAI)), retryAfter: nil) }
        for reason in [OtherError.Reason.rateLimited, .overloaded, .http(502, "x")] { XCTAssertNotNil(wait(reason)) }
        for reason in [OtherError.Reason.badKey, .noCredit, .noPictures, .unknownModel, .tooLong, .http(400, "x"), .lost("x"), .notRunning] { XCTAssertNil(wait(reason)) }
    }

    func testTheWordsNameWhoeverItWasAndNeverClaude() {
        let reasons: [OtherError.Reason] = [
            .noAddress, .noModel, .missingKey, .badKey, .noCredit, .rateLimited, .overloaded, .refused, .emptyReply, .cutOff, .noPictures, .unknownModel,
            .tooLong, .notRunning, .nothingThere, .redirected, .http(400, "x"), .lost("x"),
        ]
        for provider in OtherProvider.allCases {
            for reason in reasons {
                let words = OtherError(reason, provider: provider).localizedDescription
                XCTAssertFalse(words.contains("Claude") || words.contains("Anthropic"), words)
                XCTAssertTrue(words.hasSuffix(".") || words.hasSuffix("x"), words)
            }
        }
        XCTAssertTrue(OtherError(.noPictures, provider: .openRouter).localizedDescription.contains("can't see pictures"))
    }
}
