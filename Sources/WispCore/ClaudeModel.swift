/// The Claude models Wisp offers, fastest first. The raw value is the API's model ID.
public enum ClaudeModel: String, CaseIterable, Sendable {
    case haiku = "claude-haiku-5-5"
    case brisk = "claude-sonnet-5-5"
    case sonnet = "claude-sonnet-5-6"
    case opus = "claude-opus-5-6"

    /// For everyone who has not picked a model.
    public static let standard = ClaudeModel.sonnet

    /// The model that was picked earlier, if it is still offered.
    public init(saved: String?) {
        self = saved.flatMap(ClaudeModel.init(rawValue:)) ?? .standard
    }

    public var displayName: String {
        switch self {
        case .haiku: "Fast (Haiku 5.5)"
        case .brisk: "Brisk (Sonnet 5.5)"
        case .sonnet: "Balanced (Sonnet 5.6)"
        case .opus: "Deep (Opus 5.6)"
        }
    }

    /// Whether it writes at once and leaves out what takes thought. Whoever wants a proof read carefully is better off with Deep.
    public var isInAHurry: Bool { self == .haiku || self == .brisk }
}
