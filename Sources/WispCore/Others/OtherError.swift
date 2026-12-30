import Foundation

/// What went wrong with a model that is not Claude, in words that name whoever it was.
public struct OtherError: Error, LocalizedError, Equatable, Sendable {
    public enum Reason: Error, Equatable, Sendable {
        // Something is still to be set up.
        case noAddress, noModel, missingKey
        // The same as with Claude.
        case badKey, noCredit, rateLimited, overloaded, refused, emptyReply, cutOff
        case noPictures, unknownModel, tooLong
        /// Nothing answers at an address on this Mac.
        case notRunning
        case nothingThere, redirected
        case http(Int, String)
        /// The connection or the answer broke. The words are ready to show.
        case lost(String)
    }

    public let reason: Reason
    public let provider: OtherProvider

    public init(_ reason: Reason, provider: OtherProvider) { (self.reason, self.provider) = (reason, provider) }

    public var errorDescription: String? {
        let name = provider.subject, start = provider == .own ? "The server" : name
        return switch reason {
        case .noAddress: "Type the address of your server in the Wisp panel first."
        case .noModel: "Choose a model in the Wisp panel first."
        case .missingKey: "Add your key for \(name) in the Wisp panel first."
        case .badKey: "\(start) did not accept the key. Check it in the Wisp panel."
        case .noCredit: "Your account at \(name) is out of credit or at its limit."
        case .rateLimited: "\(start) gets too many requests, or your quota is used up. Wait a minute, then ask again."
        case .overloaded: "\(start) is too busy right now. Try again in a moment."
        case .refused: "The model declined to answer that. Try asking in another way."
        case .emptyReply: "The model sent an empty answer. Try asking again."
        case .cutOff: "The answer got too long."
        case .noPictures: "This model can't see pictures, so it can't see your screen. Choose another one in the Wisp panel."
        case .unknownModel: "\(start) does not have this model. Choose another one in the Wisp panel."
        case .tooLong: "That was too long for this model. Choose one with a larger context, or give it more in its app."
        case .notRunning: provider == .own ? "Nothing answers at this address on your Mac. Start the server first." : "\(name) does not answer. Open it and start its server."
        case .nothingThere: "\(start) has nothing at this address. Check it in the Wisp panel."
        case .redirected: "\(start) wants to send Wisp to another address, and Wisp does not follow."
        case let .http(status, message): "\(start) returned error \(status): \(message)"
        case let .lost(message): "The answer did not come through: \(message)"
        }
    }

    var isPassing: Bool {
        switch reason {
        case .rateLimited, .overloaded: true
        case let .http(status, _): (500...599).contains(status)
        default: false
        }
    }

    /// The failure of Claude that the app treats the same way.
    var alike: ClaudeError? {
        switch reason {
        case .missingKey: .missingKey
        case .badKey: .badKey
        case .noCredit: .lowCredit
        case .rateLimited: .rateLimited
        case .overloaded: .overloaded
        case .refused: .refused
        case .emptyReply: .emptyReply
        case .cutOff: .cutOff
        case .noAddress, .noModel, .noPictures, .unknownModel, .tooLong, .notRunning, .nothingThere, .redirected, .http, .lost: nil
        }
    }
}

extension ClaudeError {
    /// What to go by when a failure is handled and not shown: a refusal is one, whoever refuses.
    public var alike: ClaudeError {
        guard case let .other(error) = self else { return self }
        return error.alike ?? self
    }
}

// MARK: - Reading

extension OtherError.Reason {
    private static let maxMessageLength = 300
    private static let billingCodes: Set = [
        "insufficient_quota", "credit_balance_exhausted", "organization_spend_limit_exceeded", "project_spend_limit_exceeded", "api_key_spend_limit_exceeded",
        "organization_usage_limit_exceeded",
    ]

    /// Reads a response with a failing HTTP status.
    public static func from(status: Int, body: Data) -> OtherError.Reason {
        let answer = try? JSONSerialization.jsonObject(with: body)
        // Gemini puts the object into a list.
        let object = answer as? [String: Any] ?? (answer as? [[String: Any]])?.first
        return from(status: status, Report(object?["error"] ?? object?["detail"]))
    }

    /// Nil if the event has no error in it. Once an answer has begun, the status of the response has long been good.
    static func from(event: [String: Any]) -> OtherError.Reason? {
        guard let error = event["error"], !(error is NSNull) else { return nil }
        let report = Report(error), status = (error as? [String: Any])?["code"] as? Int
        let reason = from(status: status ?? 0, report)
        guard case let .http(_, message) = reason, status == nil else { return reason }
        return .lost(message)
    }

    private struct Report {
        let message: String?
        let codes: Set<String>

        init(_ error: Any?) {
            let fields = error as? [String: Any]
            message = fields?["message"] as? String ?? error as? String
            codes = Set(["code", "type"].compactMap { fields?[$0] as? String })
        }
    }

    private static func from(status: Int, _ report: Report) -> OtherError.Reason {
        let words = (report.message ?? "").lowercased(), codes = report.codes
        // The order counts: a sentence about pictures can also say "model" and "not found".
        if isAboutPictures(words) { return .noPictures }
        if status == 401 || codes.contains("invalid_api_key") || isAboutKey(words) { return .badKey }
        if status == 402 || !codes.isDisjoint(with: billingCodes) { return .noCredit }
        if status == 413 || codes.contains("context_length_exceeded") || isAboutLength(words) { return .tooLong }
        if codes.contains("model_not_found") || isAboutModel(words, status: status) { return .unknownModel }
        switch status {
        case 300...399: return .redirected
        case 404: return .nothingThere
        case 429: return .rateLimited
        case 503, 529: return .overloaded
        default: return .http(status, shortened(report.message ?? "The server gave no details."))
        }
    }

    // No code is documented for these, so the wording is the only sign.

    private static func isAboutPictures(_ words: String) -> Bool {
        guard ["image", "vision", "multimodal"].contains(where: words.contains), !["too large", "too many", "too big", "format"].contains(where: words.contains) else { return false }
        return ["not support", "n't support", "no endpoints", "only supported by", "unknown variant", "text only", "text-only", "mmproj", "not a vision", "not a multimodal"]
            .contains(where: words.contains)
    }

    private static func isAboutKey(_ words: String) -> Bool {
        words.contains("api key") && ["not valid", "invalid", "incorrect", "expired", "leaked"].contains(where: words.contains)
    }

    private static func isAboutLength(_ words: String) -> Bool {
        ["context length", "context window", "context size", "maximum context", "prompt is too long", "too many tokens"].contains(where: words.contains)
    }

    private static func isAboutModel(_ words: String, status: Int) -> Bool {
        guard words.contains("model") else { return false }
        return status == 404 || ["not a valid model", "does not exist", "not found"].contains(where: words.contains)
    }

    private static func shortened(_ message: String) -> String {
        message.count > maxMessageLength ? message.prefix(maxMessageLength) + "\u{2026}" : message
    }
}
