/// What the API is told about a model besides its name. The plan has none of this: the `claude` command decides there.
struct ModelSettings: Equatable, Sendable {
    /// Before the first word. Each model takes only some of these, and answers the others with error 400.
    enum Thinking: String, Sendable {
        /// Not at all. Haiku 5.5 takes it, and Sonnet 5.5 does not.
        case never = "disabled"
        /// Nor here, because Wisp gives Claude no tools. Only Sonnet 5.5 takes it, and only up to high effort.
        case betweenTools = "between_tools"
    }

    /// Nil for as much as the model likes at low effort. Sonnet 5.6 and Opus 5.6 take nothing else.
    var thinking: Thinking?
    /// Whether the API can hand a declined request to another model.
    var hasFallbacks = false
}

extension ClaudeModel {
    /// One line for each model. What everybody gets who has not chosen is `ClaudeModel.standard`.
    var settings: ModelSettings {
        switch self {
        case .haiku: ModelSettings()
        case .brisk: ModelSettings(thinking: .betweenTools)
        case .sonnet: ModelSettings(hasFallbacks: true)
        case .opus: ModelSettings(hasFallbacks: true)
        }
    }
}
