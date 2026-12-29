import Foundation

/// One captured screen, ready to send.
public struct ScreenImage: Equatable, Sendable {
    public let jpeg: Data
    public let label: String
    public let size: PixelSize

    public init(jpeg: Data, label: String, size: PixelSize) {
        self.jpeg = jpeg
        self.label = label
        self.size = size
    }
}

/// One earlier question and its answer.
public struct Exchange: Equatable, Sendable {
    public let user: String
    public let assistant: String

    public init(user: String, assistant: String) {
        self.user = user
        self.assistant = assistant
    }
}

public enum ClaudeRequestBuilder {
    private static let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    static let apiVersion = "2026-10-21"
    private static let fallbackBeta = "server-side-fallback-2026-07-01"
    private static let maxTokens = 16_000
    private static let effort = "low"

    /// Builds the streaming request. Throws `ClaudeError.missingKey` or `.badKey` if the key cannot be sent.
    public static func urlRequest(
        apiKey: String,
        model: ClaudeModel,
        system: String,
        history: [Exchange],
        images: [ScreenImage],
        prompt: String
    ) throws -> URLRequest {
        try urlRequest(apiKey: apiKey, model: model, settings: model.settings, system: system, history: history, images: images, prompt: prompt)
    }

    static func urlRequest(
        apiKey: String, model: ClaudeModel, settings: ModelSettings, system: String, history: [Exchange], images: [ScreenImage], prompt: String
    ) throws -> URLRequest {
        let key = try headerSafeKey(apiKey)
        let body = RequestBody(
            model: model.rawValue,
            maxTokens: maxTokens,
            stream: true,
            system: [SystemBlock(text: system)],
            outputConfig: OutputConfig(effort: effort),
            fallbacks: settings.hasFallbacks ? "default" : nil,
            messages: messages(history: history, images: images, prompt: prompt),
            thinking: settings.thinking.map { ThinkingChoice(type: $0.rawValue) }
        )

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue(apiVersion, forHTTPHeaderField: "anthropic-version")
        if settings.hasFallbacks {
            request.setValue(fallbackBeta, forHTTPHeaderField: "anthropic-beta")
        }
        request.httpBody = try encoder().encode(body)
        return request
    }

    /// Trims a pasted key and refuses characters that could break out of the header.
    static func headerSafeKey(_ apiKey: String) throws -> String {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw ClaudeError.missingKey }
        let printableASCII: ClosedRange<Unicode.Scalar> = "!"..."~"
        guard key.unicodeScalars.allSatisfy(printableASCII.contains) else { throw ClaudeError.badKey }
        return key
    }

    private static func messages(history: [Exchange], images: [ScreenImage], prompt: String) -> [Message] {
        // The API rejects empty text, so one blank turn would make every later question fail.
        let earlier = history
            .filter { !isBlank($0.user) && !isBlank($0.assistant) }
            .flatMap { exchange in
                [
                    Message(role: "user", content: .text(exchange.user)),
                    Message(role: "assistant", content: .text(exchange.assistant)),
                ]
            }
        let screens = images.flatMap { [Block.jpeg($0.jpeg), .text(caption(for: $0))] }
        return earlier + [Message(role: "user", content: .blocks(screens + [.text(prompt)]))]
    }

    private static func caption(for image: ScreenImage) -> String {
        "\(image.label): \(image.size.width) x \(image.size.height) pixels"
    }

    private static func isBlank(_ text: String) -> Bool {
        text.allSatisfy(\.isWhitespace)
    }

    private static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dataEncodingStrategy = .base64
        // Sorted keys keep the body stable; unescaped slashes keep base64 images from growing.
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}

// MARK: - JSON shape

private struct RequestBody: Encodable {
    let model: String
    let maxTokens: Int
    let stream: Bool
    let system: [SystemBlock]
    let outputConfig: OutputConfig
    let fallbacks: String?
    let messages: [Message]
    let thinking: ThinkingChoice?
}

/// The API takes no other field beside this one.
private struct ThinkingChoice: Encodable {
    let type: String
}

/// The instructions are the same from question to question, and an early question, a task and the one that counts all send them. The mark
/// lets the API keep them for five minutes, so they cost a fraction and are read quicker. Without it they are never kept.
private struct SystemBlock: Encodable {
    struct CacheControl: Encodable {
        var type = "ephemeral"
    }

    var type = "text"
    let text: String
    var cacheControl = CacheControl()
}

private struct OutputConfig: Encodable {
    let effort: String
}

private struct Message: Encodable {
    let role: String
    let content: Content
}

private enum Content: Encodable {
    case text(String)
    case blocks([Block])

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .text(text): try container.encode(text)
        case let .blocks(blocks): try container.encode(blocks)
        }
    }
}

private struct Block: Encodable {
    let type: String
    let text: String?
    let source: ImageSource?

    static func text(_ text: String) -> Block {
        Block(type: "text", text: text, source: nil)
    }

    static func jpeg(_ data: Data) -> Block {
        Block(type: "image", text: nil, source: ImageSource(type: "base64", mediaType: "image/jpeg", data: data))
    }
}

private struct ImageSource: Encodable {
    let type: String
    let mediaType: String
    let data: Data
}
