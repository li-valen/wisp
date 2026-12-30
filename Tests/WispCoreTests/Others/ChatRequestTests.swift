import XCTest
@testable import WispCore

final class ChatRequestTests: XCTestCase {
    private func server(_ provider: OtherProvider, key: String? = "test-key") throws -> ChatServer {
        ChatServer(provider: provider, address: try XCTUnwrap(provider.address), key: key)
    }

    private func body(_ request: URLRequest) throws -> [String: Any] {
        try XCTUnwrap(try JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: Any])
    }

    private func question(to server: ChatServer) throws -> URLRequest {
        try ChatRequestBuilder.question(
            to: server, model: "some/model", system: "Be Wisp.", history: [Exchange(user: "Hi", assistant: "Hello"), Exchange(user: "What?", assistant: " ")],
            images: [ScreenImage(jpeg: Data([0xFF, 0xD8, 0xFF]), label: "Screen 1", size: PixelSize(width: 1600, height: 1000))], prompt: "Where is Save?"
        )
    }

    func testAQuestion() throws {
        let request = try question(to: try server(.openRouter))
        XCTAssertEqual(request.url?.absoluteString, "https://openrouter.ai/api/v1/chat/completions")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
        let body = try body(request)
        XCTAssertEqual(Set(body.keys), ["model", "messages", "stream", "stream_options"])
        XCTAssertEqual(body["model"] as? String, "some/model")
        XCTAssertEqual(body["stream"] as? Bool, true)
        XCTAssertEqual((body["stream_options"] as? [String: Bool]), ["include_usage": true])

        let messages = try XCTUnwrap(body["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.map { $0["role"] as? String }, ["system", "user", "assistant", "user"], "a blank turn is left out")
        XCTAssertTrue((messages[0]["content"] as? String)?.hasPrefix("Be Wisp.") == true)
        let parts = try XCTUnwrap(messages[3]["content"] as? [[String: Any]])
        XCTAssertEqual(parts.map { $0["type"] as? String }, ["image_url", "text", "text"])
        XCTAssertEqual((parts[0]["image_url"] as? [String: String]), ["url": "data:image/jpeg;base64,/9j/"])
        XCTAssertEqual(parts[1]["text"] as? String, "Screen 1: 1600 x 1000 pixels")
        XCTAssertEqual(parts[2]["text"] as? String, "Where is Save?")
    }

    func testOnlyOpenAIIsToldToStoreNothing() throws {
        XCTAssertEqual(try body(try question(to: try server(.openAI)))["store"] as? Bool, false)
        for other in [OtherProvider.gemini, .ollama, .lmStudio] { XCTAssertNil(try body(try question(to: try server(other)))["store"]) }
    }

    func testWithoutAKeyThereIsNoHeaderForIt() throws {
        XCTAssertNil(try question(to: try server(.ollama, key: nil)).value(forHTTPHeaderField: "Authorization"))
    }

    func testAKeyThatCouldBreakOutOfItsHeaderIsNotSent() {
        XCTAssertThrowsError(try question(to: try server(.openAI, key: "a\r\nX-Evil: 1")))
    }

    func testTheKeyIsInNoAddressAndNoBody() throws {
        for request in [try question(to: try server(.gemini)), try ChatRequestBuilder.models(of: try server(.gemini))] {
            XCTAssertFalse(request.url?.absoluteString.contains("test-key") == true)
            XCTAssertFalse(String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains("test-key"))
        }
    }

    func testListsAndWhatAModelCanDo() throws {
        XCTAssertEqual(try ChatRequestBuilder.models(of: try server(.openAI)).url?.absoluteString, "https://api.openai.com/v1/models")
        XCTAssertEqual(try ChatRequestBuilder.models(of: try server(.gemini)).url?.absoluteString, "https://generativelanguage.googleapis.com/v1beta/openai/models")
        XCTAssertEqual(try ChatRequestBuilder.models(of: try server(.openRouter)).url?.absoluteString, "https://openrouter.ai/api/v1/models?limit=1000")
        XCTAssertEqual(try ChatRequestBuilder.models(of: try server(.lmStudio)).url?.absoluteString, "http://localhost:1234/v1/models")
        XCTAssertEqual(try ChatRequestBuilder.keyCheck(of: try server(.openRouter))?.url?.absoluteString, "https://openrouter.ai/api/v1/key")
        XCTAssertNil(try ChatRequestBuilder.keyCheck(of: try server(.openAI)), "its list needs the key already")

        let show = try XCTUnwrap(try ChatRequestBuilder.abilities(of: "gemma", at: try server(.ollama)))
        XCTAssertEqual(show.url?.absoluteString, "http://localhost:11434/api/show")
        XCTAssertEqual(try body(show)["model"] as? String, "gemma")
        XCTAssertEqual(try ChatRequestBuilder.abilities(of: "gemma", at: try server(.lmStudio))?.url?.absoluteString, "http://localhost:1234/api/v1/models")
        XCTAssertNil(try ChatRequestBuilder.abilities(of: "x", at: try server(.openAI)))
    }
}
