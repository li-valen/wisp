import XCTest
@testable import WispCore

/// What a stream says about tokens. The lines have the shape of the API's and of Claude Code's.
final class TokenCountTests: XCTestCase {
    private static let start = #"{"type":"message_start","message":{"id":"m","usage":{"input_tokens":812,"cache_creation_input_tokens":0,"cache_read_input_tokens":3400,"output_tokens":3}}}"#
    private static let text = #"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"It is up here."}}"#
    private static let end = #"{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":120}}"#

    private func viaKey(_ lines: String...) -> TokenTally {
        lines.compactMap { ClaudeStreamParser.read(line: "data: " + $0).tokens }.reduce(TokenTally()) { $0.hearing($1) }
    }

    private func viaPlan(_ lines: String..., helper: String = "null") -> TokenTally {
        lines.compactMap { PlanOutput.read(Data(#"{"type":"stream_event","event":\#($0),"parent_tool_use_id":\#(helper)}"#.utf8)).tokens }
            .reduce(TokenTally()) { $0.hearing($1) }
    }

    func testBothConnectionsCountAWholeAnswer() {
        let expected = TokenCount(fresh: 812, kept: 3400, written: 120, isWhole: true)
        XCTAssertEqual(viaKey(Self.start, Self.text, Self.end).count, expected)
        XCTAssertEqual(viaPlan(Self.start, Self.text, Self.end).count, expected)
        XCTAssertEqual(expected.read, 4212)
        XCTAssertEqual(expected.total, 4332)
    }

    /// The end repeats the counts of the start, or some of them. They are of the whole answer, so nothing is counted twice.
    func testTheEndReplacesWhatItNames() {
        let end = #"{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"input_tokens":812,"cache_creation_input_tokens":40,"cache_read_input_tokens":3400,"output_tokens":120}}"#
        XCTAssertEqual(viaKey(Self.start, end).count, TokenCount(fresh: 812, stored: 40, kept: 3400, written: 120, isWhole: true))
        XCTAssertEqual(viaKey(Self.start, end, end).count.total, viaKey(Self.start, end).count.total)
    }

    func testAnAnswerThatWasStoppedHasWhatWasRead() {
        let count = viaKey(Self.start, Self.text).count
        XCTAssertEqual(count.read, 4212)
        XCTAssertFalse(count.isWhole)
    }

    /// Claude Code asks again by itself when the connection is lost, and both answers were paid for.
    func testAnAnswerThatStartsOverCountsTwice() {
        let count = viaPlan(Self.start, Self.start, Self.end).count
        XCTAssertEqual(count, TokenCount(fresh: 1624, kept: 6800, written: 123, isWhole: true))
    }

    func testWhatIsNoCountIsIgnored() {
        for usage in ["null", "[]", "{}", #"{"output_tokens":"many"}"#, #"{"output_tokens":-4}"#, #"{"output_tokens":1e30}"#] {
            let line = #"{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":\#(usage)}"#
            XCTAssertEqual(viaKey(line).count.total, 0, usage)
        }
        XCTAssertEqual(viaKey(Self.text).count, TokenCount())
        XCTAssertEqual(viaPlan(Self.start, Self.end, helper: #""t1""#).count, TokenCount(), "not the answer, but a helper's")
    }

    /// The reader of the counts must not change what is read otherwise.
    func testTheEventsStayAsTheyWere() {
        XCTAssertEqual(ClaudeStreamParser.parse(line: "data: " + Self.start), .ignored)
        XCTAssertEqual(ClaudeStreamParser.parse(line: "data: " + Self.end), .stop(reason: "end_turn"))
        XCTAssertNil(ClaudeStreamParser.read(line: "data: " + Self.text).tokens)
    }
}
