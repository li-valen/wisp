import Foundation
import XCTest
@testable import WispCore

final class PlanProtocolTests: XCTestCase {
    private func parse(_ json: String) -> PlanEvent {
        PlanOutput.parse(Data(json.utf8))
    }

    private func object(_ line: Data) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: line) as? [String: Any])
    }

    private func content(_ line: Data) throws -> [[String: Any]] {
        let message = try XCTUnwrap(try object(line)["message"] as? [String: Any])
        XCTAssertEqual(message["role"] as? String, "user")
        return try XCTUnwrap(message["content"] as? [[String: Any]])
    }

    // MARK: Command line

    func testArgumentsCarryTheModelAndSystemPromptAndTurnOffTools() {
        let arguments = PlanCommand.arguments(model: .sonnet, system: "Be \"brief\"\n-x")
        func value(after flag: String) -> String? {
            arguments.firstIndex(of: flag).map { arguments[$0 + 1] }
        }
        XCTAssertEqual(value(after: "--model"), "claude-sonnet-5-6")
        XCTAssertEqual(value(after: "--system-prompt"), "Be \"brief\"\n-x")
        XCTAssertEqual(value(after: "--tools"), "")
        XCTAssertEqual(value(after: "--disallowedTools"), "mcp__*")
        XCTAssertEqual(value(after: "--effort"), "low")
        XCTAssertEqual(value(after: "--permission-mode"), "default", "The auto mode adds the home folder's path to every question")
        XCTAssertTrue(arguments.contains("--no-session-persistence"))
        XCTAssertFalse(arguments.contains("--bare"), "--bare turns off the plan sign-in")
    }

    // MARK: Input

    func testTurnIsOneLineWithLabelledImagesBeforeThePrompt() throws {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0x3E, 0x3F])
        let images = [
            ScreenImage(jpeg: jpeg, label: "Screen 1", size: PixelSize(width: 1600, height: 900)),
            ScreenImage(jpeg: jpeg, label: "Screen 2", size: PixelSize(width: 800, height: 600)),
        ]
        let line = try PlanInput.turn(images: images, prompt: "two\nlines\u{2028}\"quoted\"")
        XCTAssertEqual(line.filter { $0 == UInt8(ascii: "\n") }.count, 1)
        XCTAssertEqual(line.last, UInt8(ascii: "\n"))
        XCTAssertEqual(try object(line)["type"] as? String, "user")

        let blocks = try content(line)
        XCTAssertEqual(blocks.map { $0["type"] as? String }, ["image", "text", "image", "text", "text"])
        XCTAssertEqual(blocks[1]["text"] as? String, "Screen 1: 1600 x 900 pixels")
        XCTAssertEqual(blocks[4]["text"] as? String, "two\nlines\u{2028}\"quoted\"")
        let source = try XCTUnwrap(blocks[0]["source"] as? [String: String])
        XCTAssertEqual(source, ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()])
    }

    func testHistoryComesFirstAndOnlyWhenGiven() throws {
        let history = [Exchange(user: "Q1", assistant: "A1"), Exchange(user: "Q2", assistant: "A2")]
        let blocks = try content(try PlanInput.turn(images: [], prompt: "Q3", history: history))
        XCTAssertEqual(blocks.count, 2)
        XCTAssertEqual(
            blocks[0]["text"] as? String,
            "Earlier in this conversation, already answered:\n\nUser: Q1\nYou: A1\n\nUser: Q2\nYou: A2"
        )
        XCTAssertEqual(try content(try PlanInput.turn(images: [], prompt: "Q3")).count, 1)
    }

    func testInterruptIsAControlRequest() throws {
        let request = try object(try PlanInput.interrupt(id: "r1"))
        XCTAssertEqual(request["type"] as? String, "control_request")
        XCTAssertEqual(request["request_id"] as? String, "r1")
        XCTAssertEqual(request["request"] as? [String: String], ["subtype": "interrupt"])
    }

    // MARK: Line buffer

    func testLinesSurviveEveryPossibleCut() throws {
        let text = Data("{\"a\":\"é👋\u{2028}\"}\n\nsecond\nunfinished".utf8)
        let expected = [Data("{\"a\":\"é👋\u{2028}\"}".utf8), Data("second".utf8)]
        for cut in 0...text.count {
            let (first, early) = try PlanLineBuffer().appending(text.prefix(cut))
            let (_, late) = try first.appending(text.suffix(from: cut))
            XCTAssertEqual(early + late, expected, "cut at \(cut)")
        }
    }

    func testALineThatNeverEndsIsRefused() throws {
        let (buffer, _) = try PlanLineBuffer().appending(Data(count: PlanLineBuffer.maxLineBytes))
        XCTAssertThrowsError(try buffer.appending(Data([1])))
    }

    // MARK: Output

    func testTextDeltaBecomesText() {
        XCTAssertEqual(
            parse(#"{"type":"stream_event","new":1,"event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi\n"}},"parent_tool_use_id":null}"#),
            .text("Hi\n")
        )
    }

    func testTheStartOfAnAnswerIsNoticed() {
        XCTAssertEqual(
            parse(#"{"type":"stream_event","event":{"type":"message_start","message":{"content":[]}},"parent_tool_use_id":null}"#),
            .answerStarted
        )
    }

    func testThinkingHelpersPingsAndUnknownEventsAreIgnored() {
        for json in [
            #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"x"}}}"#,
            #"{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"x"}},"parent_tool_use_id":"t"}"#,
            #"{"type":"stream_event","event":{"type":"message_start"},"parent_tool_use_id":"t"}"#,
            #"{"type":"stream_event","event":{"type":"ping"}}"#,
            #"{"type":"system","subtype":"api_retry","attempt":1,"error":"overloaded"}"#,
            #"{"type":"assistant","message":{"content":[{"type":"text","text":"repeat"}]}}"#,
            #"{"type":"rate_limit_event","rate_limit_info":{"status":"allowed_warning","resetsAt":1}}"#,
            #"{"type":"tomorrow"}"#, #"{}"#, "[1]", "A stray notice", "",
        ] {
            XCTAssertEqual(parse(json), .ignored, json)
        }
    }

    func testACutOffEventIsNotIgnored() {
        XCTAssertEqual(parse(#"{"type":"stream_event","event":{"#), .unreadable)
    }

    func testOnlyKnownKeySourcesCountAsBillingAnAPIAccount() {
        for (source, isBilled) in [("none", false), ("oauth", false), ("ANTHROPIC_API_KEY", true), ("/login managed key", true)] {
            XCTAssertEqual(
                parse(#"{"type":"system","subtype":"init","apiKeySource":"\#(source)"}"#),
                .started(billsAPIKey: isBilled)
            )
        }
    }

    func testErrorCodesBecomeReasons() {
        let cases: [(String, PlanError)] = [
            ("authentication_failed", .signedOut), ("rate_limit", .usageLimit(resetsAt: nil)),
            ("overloaded", .overloaded), ("billing_error", .other("Text")), ("invented_later", .other("Text")),
        ]
        for (code, error) in cases {
            XCTAssertEqual(
                parse(#"{"type":"assistant","error":"\#(code)","message":{"content":[{"type":"text","text":"Text"}]}}"#),
                .problem(error)
            )
        }
        XCTAssertEqual(parse(#"{"type":"assistant","error":"server_error"}"#), .problem(.other("server_error")))
    }

    func testRejectedLimitCarriesItsResetTime() {
        XCTAssertEqual(
            parse(#"{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":1800000000}}"#),
            .limitReached(resetsAt: Date(timeIntervalSince1970: 1_800_000_000))
        )
        XCTAssertEqual(
            parse(#"{"type":"rate_limit_event","rate_limit_info":{"status":"rejected"}}"#),
            .limitReached(resetsAt: nil)
        )
    }

    func testTurnEnds() {
        let cases: [(String, PlanTurnEnd)] = [
            (#""subtype":"success","is_error":false,"result":"Hi","stop_reason":"end_turn""#, .answered("Hi")),
            (#""subtype":"success","is_error":false"#, .answered("")),
            (#""subtype":"success","is_error":false,"result":"x","stop_reason":"refusal""#, .failed(.refused)),
            (#""subtype":"success","is_error":false,"result":"x","stop_reason":"max_tokens""#, .failed(.cutOff)),
            (#""subtype":"error_during_execution","is_error":true,"terminal_reason":"aborted_streaming""#, .interrupted),
            (#""subtype":"error_max_turns","is_error":true"#, .failed(.other("Claude Code reported error_max_turns."))),
            (#""subtype":"success","is_error":true,"api_error_status":401,"result":"x""#, .failed(.signedOut)),
            (#""subtype":"success","is_error":true,"api_error_status":429,"result":"x""#, .failed(.usageLimit(resetsAt: nil))),
            (#""subtype":"success","is_error":true,"api_error_status":529,"result":"x""#, .failed(.overloaded)),
            (#""subtype":"success","is_error":true,"api_error_status":null,"result":"x""#, .failed(.other("x"))),
        ]
        for (fields, end) in cases {
            XCTAssertEqual(parse(#"{"type":"result",\#(fields)}"#), .finished(end), fields)
        }
    }

    func testReceiptNamesItsRequest() {
        XCTAssertEqual(
            parse(#"{"type":"control_response","response":{"subtype":"success","request_id":"r1","response":{}}}"#),
            .interruptReceived(id: "r1")
        )
    }

    // MARK: Status and wording

    func testOnlyAPlanSignInIsReady() {
        func status(_ json: String) -> PlanStatus { .from(output: Data(json.utf8)) }
        XCTAssertEqual(status(#"{"loggedIn":true,"authMethod":"claude.ai","email":"x"}"#), .ready)
        XCTAssertEqual(status(#"{"loggedIn":true,"authMethod":"api_key"}"#), .signedOut)
        XCTAssertEqual(status(#"{"loggedIn":false,"authMethod":"none"}"#), .signedOut)
        for broken in ["", "oops", #"{"authMethod":"claude.ai"}"#] {
            guard case .unknown = status(broken) else { return XCTFail("\(broken) must not pass for an answer") }
        }
    }

    func testEveryErrorExplainsItselfAndLongMessagesAreCut() {
        let errors: [PlanError] = [
            .missingCLI, .signedOut, .billsAPIKey, .usageLimit(resetsAt: nil), .usageLimit(resetsAt: .now),
            .usageLimit(resetsAt: .distantFuture), .overloaded, .refused, .emptyReply, .timedOut, .stopped, .other("x"),
        ]
        XCTAssertEqual(Set(errors.compactMap(\.errorDescription)).count, errors.count)
        guard case .other(let message) = PlanError.from(code: "new", message: String(repeating: "a", count: 900)) else {
            return XCTFail("Unknown codes keep their message")
        }
        XCTAssertEqual(message.count, 301)
    }
}
