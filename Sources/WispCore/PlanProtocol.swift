import Foundation

// What Wisp says to `claude -p` and how it reads the answer. Pure: no process, no files, no network.
// Shapes marked "recorded" were captured from Claude Code 2.1.296; the rest come from its published types.

// MARK: - Command line

public enum PlanCommand {
    /// Arguments for one long-lived process that answers many questions. `--bare` is left out on purpose: it turns off
    /// the plan sign-in.
    public static func arguments(model: ClaudeModel, system: String) -> [String] {
        [
            "-p",
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            "--verbose",
            "--include-partial-messages",
            "--model", model.rawValue,
            "--effort", "low",
            "--system-prompt", system,
            // There is nothing to permit. But the default is the auto mode, which adds instructions for coding agents and the
            // path of the home folder to every question.
            "--permission-mode", "default",
            "--tools", "",
            "--disallowedTools", "mcp__*",
            "--strict-mcp-config",
            "--disable-slash-commands",
            "--no-session-persistence",
        ]
    }

    public static let statusArguments = ["auth", "status", "--json"]
}

// MARK: - Input lines

public enum PlanInput {
    /// One question as one line. `history` is for a process that has not heard the conversation yet; leave it empty
    /// otherwise.
    public static func turn(images: [ScreenImage], prompt: String, history: [Exchange] = []) throws -> Data {
        let screens = images.flatMap { [InputBlock.jpeg($0.jpeg), .text(caption(for: $0))] }
        let earlier = history.isEmpty ? [] : [InputBlock.text(recap(of: history))]
        let message = InputMessage(role: "user", content: earlier + screens + [.text(prompt)])
        return try line(InputTurn(type: "user", message: message))
    }

    /// Stops the answer in progress and keeps the process. Claude Code replies with a receipt, then ends the turn.
    public static func interrupt(id: String) throws -> Data {
        try line(ControlRequest(type: "control_request", requestId: id, request: .init(subtype: "interrupt")))
    }

    /// Same wording as the API request, so both connections describe screens alike.
    private static func caption(for image: ScreenImage) -> String {
        "\(image.label): \(image.size.width) x \(image.size.height) pixels"
    }

    private static func recap(of history: [Exchange]) -> String {
        let exchanges = history.map { "User: \($0.user)\nYou: \($0.assistant)" }
        return "Earlier in this conversation, already answered:\n\n" + exchanges.joined(separator: "\n\n")
    }

    /// JSON escapes line breaks inside strings, so the only newline byte is the one that ends the line.
    private static func line(_ value: some Encodable) throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dataEncodingStrategy = .base64
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value) + Data([UInt8(ascii: "\n")])
    }
}

private struct InputTurn: Encodable {
    let type: String
    let message: InputMessage
}

private struct InputMessage: Encodable {
    let role: String
    let content: [InputBlock]
}

private struct InputBlock: Encodable {
    struct Source: Encodable {
        let type: String
        let mediaType: String
        let data: Data
    }

    let type: String
    let text: String?
    let source: Source?

    static func text(_ text: String) -> InputBlock {
        InputBlock(type: "text", text: text, source: nil)
    }

    static func jpeg(_ data: Data) -> InputBlock {
        InputBlock(type: "image", text: nil, source: Source(type: "base64", mediaType: "image/jpeg", data: data))
    }
}

private struct ControlRequest: Encodable {
    struct Request: Encodable {
        let subtype: String
    }

    let type: String
    let requestId: String
    let request: Request
}

// MARK: - Output lines

/// Cuts output into lines, however the pipe chops it up. Splits on the newline byte only, so a character that spans two
/// chunks stays whole.
public struct PlanLineBuffer: Sendable {
    public struct LineTooLong: Error {}

    public static let maxLineBytes = 4 * 1024 * 1024
    private static let newline = UInt8(ascii: "\n")
    private let partial: Data

    public init() {
        self.init(partial: Data())
    }

    private init(partial: Data) {
        self.partial = partial
    }

    public func appending(_ chunk: Data) throws -> (PlanLineBuffer, [Data]) {
        let cuts = chunk.split(separator: Self.newline, omittingEmptySubsequences: false)
        let pieces = [partial + (cuts.first ?? Data())] + cuts.dropFirst().map { Data($0) }
        guard let rest = pieces.last, pieces.allSatisfy({ $0.count <= Self.maxLineBytes }) else { throw LineTooLong() }
        return (PlanLineBuffer(partial: rest), pieces.dropLast().filter { !$0.isEmpty })
    }
}

public enum PlanEvent: Equatable, Sendable {
    /// Sent at the start of every turn. `billsAPIKey` means this process would not use the plan.
    case started(billsAPIKey: Bool)
    /// The answer starts, or starts over: after a lost connection, Claude Code asks again by itself.
    case answerStarted
    case text(String)
    /// Why the turn is failing. `finished` still follows.
    case problem(PlanError)
    case limitReached(resetsAt: Date?)
    case interruptReceived(id: String)
    case finished(PlanTurnEnd)
    /// A cut-off or garbled event, so part of the answer may be missing.
    case unreadable
    case ignored
}

public enum PlanTurnEnd: Equatable, Sendable {
    /// Carries the answer, in case it was not streamed or not all of it. When an answer has several blocks of text, this is
    /// only the last one.
    case answered(String)
    case interrupted
    case failed(PlanError)
}

public enum PlanOutput {
    private static let apiKeySources: Set<String> = ["ANTHROPIC_API_KEY", "apiKeyHelper", "/login managed key"]
    private static let interruptedReasons: Set<String> = ["aborted_streaming", "aborted_tools"]

    /// Reads one line. Unknown events and fields are ignored, and so is stray text that was never an event.
    public static func parse(_ line: Data) -> PlanEvent { read(line).event }

    /// The same, with what the line says about tokens.
    public static func read(_ line: Data) -> (event: PlanEvent, tokens: TokenNews?) {
        guard let event = JSONFields(line) else {
            return (line.first == UInt8(ascii: "{") ? .unreadable : .ignored, nil)
        }
        switch event.string("type") {
        case "system": return (started(event), nil)
        case "stream_event": return streamed(event)
        case "assistant": return (problem(event), nil)
        case "rate_limit_event": return (limit(event.object("rate_limit_info")), nil)
        case "control_response": return (receipt(event.object("response")), nil)
        case "result": return (.finished(end(event)), nil)
        default: return (.ignored, nil)
        }
    }

    private static func started(_ event: JSONFields) -> PlanEvent {
        guard event.string("subtype") == "init" else { return .ignored }
        return .started(billsAPIKey: apiKeySources.contains(event.string("apiKeySource") ?? ""))
    }

    /// Only the main answer: not thinking, and not a helper agent's text.
    private static func streamed(_ event: JSONFields) -> (event: PlanEvent, tokens: TokenNews?) {
        guard event.string("parent_tool_use_id") == nil, let inner = event.object("event") else { return (.ignored, nil) }
        switch inner.string("type") {
        case "message_start": return (.answerStarted, TokenNews(inner.fields))
        case "message_delta": return (.ignored, TokenNews(inner.fields))
        case "content_block_delta": return (text(inner.object("delta")), nil)
        default: return (.ignored, nil)
        }
    }

    private static func text(_ delta: JSONFields?) -> PlanEvent {
        guard delta?.string("type") == "text_delta", let text = delta?.string("text"), !text.isEmpty else { return .ignored }
        return .text(text)
    }

    /// A complete message repeats text that was already streamed, so it only matters when it carries an error.
    private static func problem(_ event: JSONFields) -> PlanEvent {
        guard let code = event.string("error") else { return .ignored }
        let blocks = event.object("message")?.objects("content") ?? []
        return .problem(.from(code: code, message: blocks.compactMap { $0.string("text") }.joined(separator: " ")))
    }

    private static func limit(_ info: JSONFields?) -> PlanEvent {
        guard info?.string("status") == "rejected" else { return .ignored }
        return .limitReached(resetsAt: info?.number("resetsAt").map(Date.init(timeIntervalSince1970:)))
    }

    private static func receipt(_ response: JSONFields?) -> PlanEvent {
        response?.string("request_id").map(PlanEvent.interruptReceived(id:)) ?? .ignored
    }

    /// Recorded: a signed-out turn has subtype "success" with is_error true, so the subtype alone proves nothing.
    private static func end(_ event: JSONFields) -> PlanTurnEnd {
        if interruptedReasons.contains(event.string("terminal_reason") ?? "") { return .interrupted }
        if event.string("stop_reason") == "refusal" { return .failed(.refused) }
        if ClaudeError.cutOffReasons.contains(event.string("stop_reason") ?? "") { return .failed(.cutOff) }
        let subtype = event.string("subtype") ?? "unknown"
        guard event.bool("is_error") == true || subtype != "success" else {
            return .answered(event.string("result") ?? "")
        }
        let message = event.string("result") ?? "Claude Code reported \(subtype)."
        return .failed(.from(status: event.number("api_error_status").map { Int($0) }, message: message))
    }
}

// MARK: - Sign-in status

public enum PlanStatus: Equatable, Sendable {
    case missingCLI
    /// Also covers a sign-in that would bill an API account instead of the plan.
    case signedOut
    case ready
    /// The check itself failed; the text says how.
    case unknown(String)

    /// Reads `claude auth status --json`. It exits with 1 when signed out, so only the text counts. The output can name
    /// the account; nothing but the two fields below is looked at.
    public static func from(output: Data) -> PlanStatus {
        guard let fields = JSONFields(output), let isLoggedIn = fields.bool("loggedIn") else {
            return .unknown("Claude Code did not say whether you are signed in.")
        }
        return isLoggedIn && fields.string("authMethod") == "claude.ai" ? .ready : .signedOut
    }
}

// MARK: - Errors

public enum PlanError: Error, LocalizedError, Equatable, Sendable {
    case missingCLI
    case signedOut
    case billsAPIKey
    case usageLimit(resetsAt: Date?)
    case overloaded
    case refused
    case emptyReply
    case cutOff
    case timedOut
    case stopped
    case other(String)

    private static let maxMessageLength = 300

    static func from(code: String, message: String) -> PlanError {
        switch code {
        case "authentication_failed": .signedOut
        case "rate_limit": .usageLimit(resetsAt: nil)
        case "overloaded": .overloaded
        default: .other(shortened(message.isEmpty ? code : message))
        }
    }

    static func from(status: Int?, message: String) -> PlanError {
        switch status {
        case 401: .signedOut
        case 429: .usageLimit(resetsAt: nil)
        case 529: .overloaded
        default: .other(shortened(message))
        }
    }

    public var errorDescription: String? {
        switch self {
        case .missingCLI: "Claude Code is not installed on this Mac. Install it to use your Claude plan."
        case .signedOut: "Wisp is not signed in to your Claude plan yet. Open the Wisp panel to see how."
        case .billsAPIKey: "Claude Code is signed in with an API account, not your Claude plan. Sign in again with your plan."
        case let .usageLimit(resetsAt): "Your Claude plan has reached its usage limit." + Self.resetNote(resetsAt)
        case .overloaded: "Claude is overloaded right now. Try again in a moment."
        case .refused: "Claude declined to answer that. Try asking in another way."
        case .emptyReply: "Claude sent an empty answer. Try asking again."
        case .cutOff: "The answer got too long."
        case .timedOut: "Claude took too long to answer."
        case .stopped: "Claude Code stopped before it finished. Try again; if it keeps happening, update Claude Code."
        case let .other(message): "The answer did not come through: \(message)"
        }
    }

    private static func resetNote(_ date: Date?) -> String {
        guard let date else { return " Try again later." }
        let isToday = Calendar.current.isDateInToday(date)
        return " It resets \(date.formatted(date: isToday ? .omitted : .abbreviated, time: .shortened))."
    }

    private static func shortened(_ message: String) -> String {
        message.count > maxMessageLength ? message.prefix(maxMessageLength) + "\u{2026}" : message
    }
}

// MARK: - Tolerant JSON

/// A JSON object read field by field, so a new or changed field elsewhere never breaks the ones Wisp uses.
private struct JSONFields {
    let fields: [String: Any]

    init?(_ data: Data) {
        guard let fields = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        self.fields = fields
    }

    private init(fields: [String: Any]) {
        self.fields = fields
    }

    func string(_ name: String) -> String? { fields[name] as? String }
    func bool(_ name: String) -> Bool? { fields[name] as? Bool }
    func number(_ name: String) -> Double? { (fields[name] as? NSNumber)?.doubleValue }
    func object(_ name: String) -> JSONFields? { (fields[name] as? [String: Any]).map(JSONFields.init(fields:)) }
    func objects(_ name: String) -> [JSONFields] { (fields[name] as? [[String: Any]] ?? []).map(JSONFields.init(fields:)) }
}
