import Foundation

/// One of the servers, with the key that was saved for it.
public struct ChatServer: Sendable {
    public let provider: OtherProvider
    public let address: ServerAddress
    let key: String?

    public init(provider: OtherProvider, address: ServerAddress, key: String?) { (self.provider, self.address, self.key) = (provider, address, key) }
}

/// Builds what is sent to a model that is not Claude, in the form of OpenAI's chat completions.
///
/// Only the fields that every one of these servers knows are in it, because some answer an unknown one with an error. So there is no limit for the length
/// (`max_tokens` for some, `max_completion_tokens` for others) and no `reasoning_effort`, which many models turn down.
public enum ChatRequestBuilder {
    /// Somebody is looking at the panel and waits.
    private static let listTimeout: TimeInterval = 15
    private static let mostModels = "1000"

    /// Behind Wisp's own instructions, which are written for Claude.
    static let note = """
    About these instructions
    They were written for Claude. You are another model, and they count for you just the same. Three things that others get wrong:
    - Write plain text. No code fence and no markdown, also not around draw lines.
    - A line that begins with @ begins with that very sign: no space, bullet or quote before it.
    - Coordinates are whole pixels of the picture, whose size stands below it, x before y, from its top left corner. Never scale them to 1000 or to 1.
    """

    /// Throws `ClaudeError.badKey` if the key cannot be sent.
    public static func question(
        to server: ChatServer, model: String, system: String, history: [Exchange], images: [ScreenImage], prompt: String
    ) throws -> URLRequest {
        let earlier = history.filter { !isBlank($0.user) && !isBlank($0.assistant) }.flatMap {
            [ChatMessage(role: "user", content: .text($0.user)), ChatMessage(role: "assistant", content: .text($0.assistant))]
        }
        let screens = images.flatMap { [ChatPart.jpeg($0.jpeg), .text("\($0.label): \($0.size.width) x \($0.size.height) pixels")] }
        let body = ChatBody(
            model: model,
            messages: [ChatMessage(role: "system", content: .text(system + "\n\n" + note))] + earlier
                + [ChatMessage(role: "user", content: .parts(screens + [.text(prompt)]))],
            // Without it, a project at OpenAI may be set to keep every answer.
            store: server.provider == .openAI ? false : nil
        )
        return try post(body, to: server.address.appending("chat/completions"), for: server)
    }

    /// The models that the provider has.
    public static func models(of server: ChatServer) throws -> URLRequest {
        let address = server.address.appending("models")
        guard server.provider == .openRouter else { return try get(address, for: server) }
        return try get(address.appending(queryItems: [URLQueryItem(name: "limit", value: mostModels)]), for: server)
    }

    /// Asks about the key alone. Nil if the list of models needs it anyway. OpenRouter hands its list to everybody.
    public static func keyCheck(of server: ChatServer) throws -> URLRequest? {
        server.provider == .openRouter ? try get(server.address.appending("key"), for: server) : nil
    }

    /// Asks what a model can do, where the list does not say it. Both servers have an address of their own for that.
    public static func abilities(of model: String, at server: ChatServer) throws -> URLRequest? {
        switch server.provider {
        case .ollama: try server.address.atRoot("/api/show").map { try post(["model": model], to: $0, for: server, timeout: listTimeout) }
        case .lmStudio: try server.address.atRoot("/api/v1/models").map { try get($0, for: server) }
        case .openAI, .gemini, .openRouter, .own: nil
        }
    }

    // MARK: - Requests

    private static func get(_ address: URL, for server: ChatServer) throws -> URLRequest {
        let request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: listTimeout)
        return try with(server.key, request)
    }

    private static func post(_ body: some Encodable, to address: URL, for server: ChatServer, timeout: TimeInterval? = nil) throws -> URLRequest {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var request = URLRequest(url: address)
        if let timeout { request.timeoutInterval = timeout }
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try encoder.encode(body)
        return try with(server.key, request)
    }

    private static func with(_ key: String?, _ request: URLRequest) throws -> URLRequest {
        guard let key else { return request }
        var request = request
        request.setValue("Bearer " + (try ClaudeRequestBuilder.headerSafeKey(key)), forHTTPHeaderField: "Authorization")
        return request
    }

    private static func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }
}

// MARK: - JSON shape

private struct ChatBody: Encodable {
    struct StreamOptions: Encodable { var includeUsage = true }

    let model: String
    let messages: [ChatMessage]
    var stream = true
    /// Has the counts of tokens come at the end.
    var streamOptions = StreamOptions()
    let store: Bool?
}

private struct ChatMessage: Encodable {
    enum Content: Encodable {
        case text(String)
        case parts([ChatPart])

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case let .text(text): try container.encode(text)
            case let .parts(parts): try container.encode(parts)
            }
        }
    }

    let role: String
    let content: Content
}

private struct ChatPart: Encodable {
    struct Address: Encodable { let url: String }

    let type: String
    var text: String?
    var imageUrl: Address?

    static func text(_ text: String) -> ChatPart { ChatPart(type: "text", text: text) }
    static func jpeg(_ data: Data) -> ChatPart { ChatPart(type: "image_url", imageUrl: Address(url: "data:image/jpeg;base64," + data.base64EncodedString())) }
}
