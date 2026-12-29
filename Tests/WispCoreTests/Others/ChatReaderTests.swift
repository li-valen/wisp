import XCTest
@testable import WispCore

final class ChatReaderTests: XCTestCase {
    private func reader() -> ChatReader { ChatReader(tidy: AnswerTidy { $0 == "circle" }) }
    private func says(_ text: String, _ end: String? = nil) -> String {
        #"data: {"choices":[{"delta":{"content":"\#(text)"}"# + (end.map { #","finish_reason":"\#($0)""# } ?? "") + "}]}"
    }

    func testAWholeReplyWithCountsBehindIt() {
        var reader = reader()
        XCTAssertEqual(reader.read(line: says("Hi")).words, "Hi")
        XCTAssertEqual(reader.read(line: says(" there", "stop")), ChatReader.Heard(words: " there"))
        XCTAssertTrue(reader.isOver && !reader.isDone)
        XCTAssertNotNil(reader.read(line: #"data: {"choices":[],"usage":{"prompt_tokens":1,"completion_tokens":1}}"#).tokens)
        XCTAssertEqual(reader.read(line: "data: [DONE]"), ChatReader.Heard())
        XCTAssertTrue(reader.isDone)
        XCTAssertEqual(reader.close(after: ""), ChatReader.Heard())
    }

    func testTheLastEventMayRepeatHowItEnded() {
        var reader = reader()
        _ = reader.read(line: says("Hi", "stop"))
        XCTAssertEqual(reader.read(line: says("", "stop")), ChatReader.Heard())
        XCTAssertNil(reader.read(line: #"data: {"error":{"message":"late"}}"#).failure)
    }

    func testDoneAloneIsAnEnd() {
        var reader = reader()
        _ = reader.read(line: says("Hi"))
        XCTAssertNil(reader.read(line: "data: [DONE]").failure)
        XCTAssertTrue(reader.isOver)
    }

    func testAConnectionThatClosesInTheMiddle() {
        var reader = reader()
        _ = reader.read(line: says("Hi"))
        XCTAssertEqual(reader.close(after: ""), ChatReader.Heard(failure: .lost("The connection closed.")))
    }

    func testTheLastLineNeedsNoLineBreak() {
        var (one, other) = (reader(), reader())
        XCTAssertEqual(one.close(after: says("Hi", "stop")), ChatReader.Heard(words: "Hi"))
        XCTAssertEqual(other.close(after: #"{"error":"no memory"}"#).failure, .lost("no memory"))
    }

    func testNothingButThoughtsIsAnEmptyAnswer() {
        var reader = reader()
        XCTAssertEqual(reader.read(line: says("<think>hm</think>", "stop")).failure, .emptyReply)
    }

    func testWordsBeforeACutAreHandedOut() {
        var reader = reader()
        XCTAssertEqual(reader.read(line: says("- @cir", "length")), ChatReader.Heard(words: "- @cir", failure: .cutOff))
    }

    func testAModelThatNeverStopsIsStopped() {
        var reader = reader()
        XCTAssertNil(reader.read(line: says(String(repeating: "a", count: ChatReader.longestAnswer))).failure)
        XCTAssertEqual(reader.read(line: says("b")).failure, .cutOff)
    }
}
