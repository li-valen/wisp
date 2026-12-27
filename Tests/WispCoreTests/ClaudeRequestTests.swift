import Foundation
import XCTest
@testable import WispCore

final class ClaudeRequestTests: XCTestCase {
    private let key = "test-key-not-real"

    // MARK: Models

    func testModelIdentifiersMatchTheAPI() {
        XCTAssertEqual(
            ClaudeModel.allCases.map(\.rawValue),
            ["claude-haiku-5-5", "claude-sonnet-5-6", "claude-opus-5-6"]
        )
    }

    func testModelsAreNamedByWhatTheyAreGoodFor() {
        XCTAssertEqual(
            ClaudeModel.allCases.map(\.displayName), ["Fast (Haiku 5.5)", "Balanced (Sonnet 5.6)", "Deep (Opus 5.6)"]
        )
    }

    func testBalancedIsTheDefaultAndASavedChoiceIsKept() {
        XCTAssertEqual(ClaudeModel(saved: nil), .sonnet)
        XCTAssertEqual(ClaudeModel(saved: "claude-retired-1"), .sonnet)
        for model in ClaudeModel.allCases { XCTAssertEqual(ClaudeModel(saved: model.rawValue), model) }
    }

    func testOnlyHaikuLacksFallbacks() {
        XCTAssertTrue(ClaudeModel.opus.supportsFallbacks)
        XCTAssertTrue(ClaudeModel.sonnet.supportsFallbacks)
        XCTAssertFalse(ClaudeModel.haiku.supportsFallbacks)
    }

    // MARK: Body

    func testBodyIsExactForOpusWithHistoryAndTwoScreens() throws {
        let request = try makeRequest(
            model: .opus,
            history: [Exchange(user: "What is this?", assistant: "A calendar.")],
            images: [
                ScreenImage(
                    jpeg: Data([0xFF, 0xD8, 0xFF]),
                    label: "Screen 1 of 2, cursor here",
                    size: PixelSize(width: 1600, height: 1000)
                ),
                ScreenImage(
                    jpeg: Data([0x01, 0x02, 0x03]),
                    label: "Screen 2 of 2",
                    size: PixelSize(width: 1280, height: 720)
                ),
            ],
            prompt: "Where do I click?"
        )

        let expected = [
            #"{"fallbacks":"default","max_tokens":16000,"messages":["#,
            #"{"content":"What is this?","role":"user"},"#,
            #"{"content":"A calendar.","role":"assistant"},"#,
            #"{"content":["#,
            #"{"source":{"data":"/9j/","media_type":"image/jpeg","type":"base64"},"type":"image"},"#,
            #"{"text":"Screen 1 of 2, cursor here: 1600 x 1000 pixels","type":"text"},"#,
            #"{"source":{"data":"AQID","media_type":"image/jpeg","type":"base64"},"type":"image"},"#,
            #"{"text":"Screen 2 of 2: 1280 x 720 pixels","type":"text"},"#,
            #"{"text":"Where do I click?","type":"text"}"#,
            #"],"role":"user"}],"#,
            #""model":"claude-opus-5-6","output_config":{"effort":"low"},"stream":true,"system":[{"cache_control":{"type":"ephemeral"},"text":"Be brief.","type":"text"}]}"#,
        ].joined()
        XCTAssertEqual(try bodyText(request), expected)
    }

    func testBodyIsExactForHaikuWithoutFallbacksOrImages() throws {
        let request = try makeRequest(model: .haiku, prompt: "Hi")

        let expected = [
            #"{"max_tokens":16000,"messages":[{"content":[{"text":"Hi","type":"text"}],"role":"user"}],"#,
            #""model":"claude-haiku-5-5","output_config":{"effort":"low"},"stream":true,"system":[{"cache_control":{"type":"ephemeral"},"text":"Be brief.","type":"text"}]}"#,
        ].joined()
        XCTAssertEqual(try bodyText(request), expected)
    }

    func testNoModelSendsFieldsTheAPIRejects() throws {
        for model in ClaudeModel.allCases {
            let object = try bodyObject(makeRequest(model: model, prompt: "Hi"))
            for field in ["thinking", "temperature", "top_p", "top_k"] {
                XCTAssertNil(object[field], "\(model) sent \(field)")
            }
            let messages = try XCTUnwrap(object["messages"] as? [[String: Any]])
            XCTAssertEqual(messages.last?["role"] as? String, "user", "\(model) sent a prefill")
        }
    }

    func testTextWithQuotesNewlinesAndEmojiSurvives() throws {
        let prompt = "Say \"hi\"\nthen C:\\temp \u{1F525} \u{2028}end"

        let object = try bodyObject(makeRequest(model: .sonnet, prompt: prompt))

        let messages = try XCTUnwrap(object["messages"] as? [[String: Any]])
        let blocks = try XCTUnwrap(messages.last?["content"] as? [[String: Any]])
        XCTAssertEqual(blocks.last?["text"] as? String, prompt)
    }

    func testBlankExchangesAreLeftOutBecauseTheAPIRejectsEmptyText() throws {
        let history = [
            Exchange(user: "First", assistant: "One"),
            Exchange(user: "Second", assistant: " \n"),
            Exchange(user: "", assistant: "Three"),
        ]

        let object = try bodyObject(makeRequest(model: .opus, history: history, prompt: "Now"))

        let messages = try XCTUnwrap(object["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.compactMap { $0["role"] as? String }, ["user", "assistant", "user"])
        XCTAssertEqual(messages.first?["content"] as? String, "First")
    }

    // MARK: Address and headers

    func testRequestPostsToTheMessagesEndpoint() throws {
        let request = try makeRequest(model: .opus, prompt: "Hi")
        XCTAssertEqual(request.url?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(request.httpMethod, "POST")
    }

    func testHeadersAreExactForModelsWithFallbacks() throws {
        for model in [ClaudeModel.opus, .sonnet] {
            let request = try makeRequest(model: model, prompt: "Hi")
            XCTAssertEqual(lowercasedHeaders(request), [
                "content-type": "application/json",
                "x-api-key": key,
                "anthropic-version": "2026-10-21",
                "anthropic-beta": "server-side-fallback-2026-07-01",
            ])
        }
    }

    func testHeadersAreExactForHaiku() throws {
        let request = try makeRequest(model: .haiku, prompt: "Hi")
        XCTAssertEqual(lowercasedHeaders(request), [
            "content-type": "application/json",
            "x-api-key": key,
            "anthropic-version": "2026-10-21",
        ])
    }

    func testKeyNeverAppearsInTheBodyOrAddress() throws {
        let request = try makeRequest(model: .opus, prompt: "Hi")
        XCTAssertFalse(try bodyText(request).contains(key))
        XCTAssertFalse(try XCTUnwrap(request.url).absoluteString.contains(key))
    }

    // MARK: Key checks

    func testPastedKeyIsTrimmed() throws {
        let request = try makeRequest(apiKey: "  \(key)\r\n", model: .opus, prompt: "Hi")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), key)
    }

    func testBlankKeyThrowsMissingKey() {
        for blank in ["", "  \n"] {
            XCTAssertThrowsError(try makeRequest(apiKey: blank, model: .opus, prompt: "Hi")) {
                XCTAssertEqual($0 as? ClaudeError, .missingKey)
            }
        }
    }

    func testKeyThatCannotBeAHeaderThrowsBadKey() {
        for bad in ["abc\r\nX-Other: 1", "abc def", "clé", "abc\u{0}def"] {
            XCTAssertThrowsError(try makeRequest(apiKey: bad, model: .opus, prompt: "Hi")) {
                XCTAssertEqual($0 as? ClaudeError, .badKey)
            }
        }
    }

    // MARK: Helpers

    private func makeRequest(
        apiKey: String? = nil,
        model: ClaudeModel,
        history: [Exchange] = [],
        images: [ScreenImage] = [],
        prompt: String
    ) throws -> URLRequest {
        try ClaudeRequestBuilder.urlRequest(
            apiKey: apiKey ?? key,
            model: model,
            system: "Be brief.",
            history: history,
            images: images,
            prompt: prompt
        )
    }

    private func bodyText(_ request: URLRequest) throws -> String {
        String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
    }

    private func bodyObject(_ request: URLRequest) throws -> [String: Any] {
        let object = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody))
        return try XCTUnwrap(object as? [String: Any])
    }

    private func lowercasedHeaders(_ request: URLRequest) -> [String: String] {
        let pairs = (request.allHTTPHeaderFields ?? [:]).map { ($0.key.lowercased(), $0.value) }
        return Dictionary(uniqueKeysWithValues: pairs)
    }
}
