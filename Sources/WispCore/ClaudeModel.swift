/// The Claude models Wisp offers. The raw value is the API's model ID.
public enum ClaudeModel: String, CaseIterable, Sendable {
    case opus = "claude-opus-5-6"
    case sonnet = "claude-sonnet-5-6"
    case haiku = "claude-haiku-5-5"

    public var displayName: String {
        switch self {
        case .opus: "Claude Opus 5.6"
        case .sonnet: "Claude Sonnet 5.6"
        case .haiku: "Claude Haiku 5.5"
        }
    }

    /// Whether the API can hand a declined request to another model. It has no such fallback for Haiku.
    public var supportsFallbacks: Bool {
        switch self {
        case .opus, .sonnet: true
        case .haiku: false
        }
    }
}
