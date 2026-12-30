import Foundation

// MARK: - Stream events

public enum StreamEvent: Equatable, Sendable {
    case text(String)
    case stop(reason: String)
    case error(type: String, message: String)
    case ignored
}

public enum ClaudeStreamParser {
    private static let dataPrefix = "data:"

    /// Reads one line of the server-sent event stream. Every event repeats its type inside the JSON, so only
    /// "data:" lines matter. Event, delta and field names Wisp does not know are ignored; data that is not JSON is
    /// an error, and its message never repeats the content.
    public static func parse(line: String) -> StreamEvent { read(line: line).event }

    /// The same, with what the line says about tokens.
    public static func read(line: String) -> (event: StreamEvent, tokens: TokenNews?) {
        guard line.hasPrefix(dataPrefix) else { return (.ignored, nil) }
        let payload = line.dropFirst(dataPrefix.count).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !payload.isEmpty else { return (.ignored, nil) }
        guard let event = JSONObject(Data(payload.utf8)) else {
            return (.error(type: "invalid_stream", message: "Part of the reply could not be read."), nil)
        }

        switch event.string("type") {
        case "content_block_delta": return (textEvent(event.object("delta")), nil)
        case "message_start": return (.ignored, TokenNews(event.fields))
        case "message_delta": return (stopEvent(event.object("delta")), TokenNews(event.fields))
        case "error": return (errorEvent(event.object("error")), nil)
        default: return (.ignored, nil)
        }
    }

    private static func textEvent(_ delta: JSONObject?) -> StreamEvent {
        guard delta?.string("type") == "text_delta", let text = delta?.string("text"), !text.isEmpty else {
            return .ignored
        }
        return .text(text)
    }

    private static func stopEvent(_ delta: JSONObject?) -> StreamEvent {
        guard let reason = delta?.string("stop_reason") else { return .ignored }
        return .stop(reason: reason)
    }

    private static func errorEvent(_ error: JSONObject?) -> StreamEvent {
        .error(
            type: error?.string("type") ?? "api_error",
            message: error?.string("message") ?? "Claude reported a problem without details."
        )
    }
}

// MARK: - Errors

public enum ClaudeError: Error, LocalizedError, Equatable, Sendable {
    case missingKey
    case badKey
    case lowCredit
    case rateLimited
    case overloaded
    case refused
    case emptyReply
    /// It got as long as an answer may be. All the words came, but the last line may be half of one, and half a line must not be carried out.
    case cutOff
    case http(Int, String)
    case stream(String)
    /// Only happens with the Claude plan. See `from(plan:)`.
    case plan(PlanError)
    /// From a model that is not Claude. See `alike`.
    case other(OtherError)

    private static let maxMessageLength = 300
    /// Why Claude stopped in the middle of an answer.
    static let cutOffReasons: Set<String> = ["max_tokens", "model_context_window_exceeded"]

    /// Maps a response with a failing HTTP status.
    public static func from(status: Int, body: Data) -> ClaudeError {
        let error = JSONObject(body)?.object("error")
        let message = error?.string("message")
        let code = error?.object("details")?.string("error_code")
        if isBillingProblem(status: status, code: code, message: message) { return .lowCredit }
        if let known = known(type: error?.string("type")) ?? known(status: status) { return known }
        return .http(status, shortened(message ?? "The server gave no details."))
    }

    /// The error a stream event stands for, or nil if the reply is still fine.
    public static func from(event: StreamEvent) -> ClaudeError? {
        switch event {
        case .stop(reason: "refusal"): .refused
        case let .stop(reason) where cutOffReasons.contains(reason): .cutOff
        case let .error(type, message): known(type: type) ?? .stream(shortened(message))
        case .stop, .text, .ignored: nil
        }
    }

    /// The same failure in the terms both connections share, so a declined or empty answer is treated alike.
    public static func from(plan error: PlanError) -> ClaudeError {
        switch error {
        case .overloaded: .overloaded
        case .refused: .refused
        case .emptyReply: .emptyReply
        case .cutOff: .cutOff
        case .timedOut: .stream("Claude took too long to answer.")
        case let .other(message): .stream(message)
        case .missingCLI, .signedOut, .billsAPIKey, .usageLimit, .stopped: .plan(error)
        }
    }

    public var errorDescription: String? {
        switch self {
        case .missingKey: "Add your Anthropic API key in the Wisp panel first."
        case .badKey: "Anthropic did not accept this API key. Check it in the Wisp panel."
        case .lowCredit: "Your Anthropic account is out of credit or at its spending limit. Check Billing in the Claude Console."
        case .rateLimited: "That was too many requests in a short time. Wait a minute, then ask again."
        case .overloaded: "Claude is overloaded right now. Try again in a moment."
        case .refused: "Claude declined to answer that. Try asking in another way."
        case .emptyReply: "Claude sent an empty answer. Try asking again."
        case .cutOff: "The answer got too long."
        case let .http(status, message): "Claude returned error \(status): \(message)"
        case let .stream(message): "The answer did not come through: \(message)"
        case let .plan(error): error.errorDescription
        case let .other(error): error.errorDescription
        }
    }

    /// An empty balance arrives as an ordinary 400 with no documented code, so its wording is the only sign.
    /// A monthly spend cap arrives as a 429, but waiting a minute does not help.
    private static func isBillingProblem(status: Int, code: String?, message: String?) -> Bool {
        if code == "enforced_spend_limit_reached" { return true }
        return status == 400 && message?.localizedCaseInsensitiveContains("credit balance") == true
    }

    private static func known(type: String?) -> ClaudeError? {
        switch type {
        case "authentication_error": .badKey
        case "billing_error": .lowCredit
        case "rate_limit_error": .rateLimited
        case "overloaded_error": .overloaded
        default: nil
        }
    }

    private static func known(status: Int) -> ClaudeError? {
        switch status {
        case 401: .badKey
        case 402: .lowCredit
        case 429: .rateLimited
        case 529: .overloaded
        default: nil
        }
    }

    private static func shortened(_ message: String) -> String {
        message.count > maxMessageLength ? message.prefix(maxMessageLength) + "\u{2026}" : message
    }
}

// MARK: - Tolerant JSON

/// A JSON object read field by field, so a new or changed field elsewhere never breaks the ones Wisp uses.
private struct JSONObject {
    let fields: [String: Any]

    /// Nil if the data is not a JSON object.
    init?(_ data: Data) {
        guard let fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        self.fields = fields
    }

    private init(fields: [String: Any]) {
        self.fields = fields
    }

    func string(_ name: String) -> String? {
        fields[name] as? String
    }

    func object(_ name: String) -> JSONObject? {
        (fields[name] as? [String: Any]).map(JSONObject.init(fields:))
    }
}
