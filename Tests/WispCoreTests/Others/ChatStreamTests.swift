import XCTest
@testable import WispCore

final class ChatStreamTests: XCTestCase {
    private func read(_ line: String) -> ChatNews { ChatStreamParser.read(line: line) }

    func testText() {
        XCTAssertEqual(read(#"data: {"choices":[{"index":0,"delta":{"content":"Hi"},"finish_reason":null}],"usage":null}"#).text, "Hi")
        XCTAssertEqual(read(#"data:{"choices":[{"delta":{"content":"Hi"}}]}"#).text, "Hi")
    }

    func testWhatIsNoTextIsLeftOut() {
        for line in [
            "", ": OPENROUTER PROCESSING", "event: x", "data:", #"data: {"choices":[{"delta":{"role":"assistant","content":""}}]}"#,
            #"data: {"choices":[{"delta":{"reasoning":"hm","reasoning_content":"hm"}}]}"#, #"data: {"choices":[]}"#, #"data: {"new":1}"#,
            #"data: {"choices":[{"delta":{"content":null},"finish_reason":""}]}"#,
        ] { XCTAssertEqual(read(line), ChatNews(), line) }
    }

    func testTheEnd() {
        func end(_ reason: String) -> ChatNews { read(#"data: {"choices":[{"delta":{"content":"."},"finish_reason":"\#(reason)"}]}"#) }
        XCTAssertEqual(end("stop").ending, .whole)
        XCTAssertEqual(end("stop").text, ".", "text in the same event counts")
        XCTAssertEqual(end("something_new").ending, .whole)
        XCTAssertEqual(end("length").ending, .failed(.cutOff))
        XCTAssertEqual(end("content_filter").ending, .failed(.refused))
        XCTAssertTrue(read("data: [DONE]").isDone)
    }

    func testARefusal() {
        XCTAssertEqual(read(#"data: {"choices":[{"delta":{"refusal":"I can't"}}]}"#).ending, .failed(.refused))
    }

    func testAnErrorInTheMiddle() {
        XCTAssertEqual(
            read(#"data: {"error":{"code":429,"message":"slow"},"choices":[{"delta":{"content":""},"finish_reason":"error"}]}"#).ending, .failed(.rateLimited)
        )
        XCTAssertEqual(read(#"{"error":"the runner stopped"}"#).ending, .failed(.lost("the runner stopped")))
        XCTAssertEqual(read(#"data: {"error":{"message":"boom","type":"api_error"}}"#).ending, .failed(.lost("boom")))
        XCTAssertEqual(read(#"data: {"choices":[{"delta":{},"finish_reason":"error"}]}"#).ending, .failed(.lost("The model stopped with an error.")))
        XCTAssertEqual(read("data: {broken").ending, .failed(.lost("Part of the reply could not be read.")))
    }

    func testWhatItTook() throws {
        let news = try XCTUnwrap(read("""
        data: {"choices":[],"usage":{"prompt_tokens":100,"completion_tokens":20,"prompt_tokens_details":{"cached_tokens":60,"cache_write_tokens":10},"cost":0.0125}}
        """).tokens)
        XCTAssertEqual(TokenTally().hearing(news).count, TokenCount(fresh: 30, stored: 10, kept: 60, written: 20, isWhole: true, credits: 0.0125))
    }

    func testOddCountsAreNotBelieved() throws {
        XCTAssertNil(read(#"data: {"usage":{}}"#).tokens)
        let odd = try XCTUnwrap(read(#"data: {"usage":{"prompt_tokens":5,"completion_tokens":-3,"prompt_tokens_details":{"cached_tokens":50},"cost":-1}}"#).tokens)
        let count = TokenTally().hearing(odd).count
        XCTAssertEqual([count.fresh, count.kept, count.written], [0, 5, 0])
        XCTAssertNil(count.credits)
    }
}
