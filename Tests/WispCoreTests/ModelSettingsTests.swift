import Foundation
import XCTest
@testable import WispCore

/// What goes out for each line of the table, and for the lines that are raced against them.
final class ModelSettingsTests: XCTestCase {
    func testWhatEachModelIsTold() {
        XCTAssertEqual(ClaudeModel.haiku.settings, ModelSettings())
        XCTAssertEqual(ClaudeModel.brisk.settings, ModelSettings(thinking: .betweenTools))
        for model in [ClaudeModel.sonnet, .opus] { XCTAssertEqual(model.settings, ModelSettings(hasFallbacks: true), "neither can leave thinking out") }
    }

    func testSonnet55AnswersWithoutThinkingFirst() throws {
        let request = try request(.brisk)
        XCTAssertEqual(try body(request), [
            #"{"max_tokens":16000,"messages":[{"content":[{"text":"Hi","type":"text"}],"role":"user"}],"model":"claude-sonnet-5-5","#,
            #""output_config":{"effort":"low"},"stream":true,"system":[{"cache_control":{"type":"ephemeral"},"text":"Be brief.","type":"text"}],"#,
            #""thinking":{"type":"between_tools"}}"#,
        ].joined())
        XCTAssertNil(request.value(forHTTPHeaderField: "anthropic-beta"))
    }

    /// Not in the table yet: nobody has compared its answers.
    func testHaikuCanBeToldToLeaveItOut() throws {
        XCTAssertEqual(try body(try request(.haiku, ModelSettings(thinking: .never))), [
            #"{"max_tokens":16000,"messages":[{"content":[{"text":"Hi","type":"text"}],"role":"user"}],"model":"claude-haiku-5-5","#,
            #""output_config":{"effort":"low"},"stream":true,"system":[{"cache_control":{"type":"ephemeral"},"text":"Be brief.","type":"text"}],"#,
            #""thinking":{"type":"disabled"}}"#,
        ].joined())
    }

    /// Sonnet 5.6 and Opus 5.6 refuse the whole request if it says anything about thinking.
    func testTheOthersSayNothingAboutIt() throws {
        for model in [ClaudeModel.haiku, .sonnet, .opus] { XCTAssertFalse(try body(try request(model)).contains("thinking"), "\(model)") }
    }

    private func request(_ model: ClaudeModel, _ settings: ModelSettings? = nil) throws -> URLRequest {
        try ClaudeRequestBuilder.urlRequest(
            apiKey: "test-key-not-real", model: model, settings: settings ?? model.settings, system: "Be brief.", history: [], images: [], prompt: "Hi"
        )
    }

    private func body(_ request: URLRequest) throws -> String { String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self) }
}
