import Foundation

/// Whose models Wisp can ask besides Claude. All of them speak the protocol that OpenAI's chat completions began. Which page of their documentation each address
/// comes from stands in CONTRACT.md.
public enum OtherProvider: String, CaseIterable, Sendable {
    case openAI = "openai"
    case gemini
    case openRouter = "openrouter"
    case ollama
    case lmStudio = "lmstudio"
    /// Any other server, at an address that the person types.
    case own

    /// Whether a question can be asked without a key.
    public enum KeyUse: Sendable { case needed, possible, none }

    public var name: String {
        switch self {
        case .openAI: "OpenAI"
        case .gemini: "Google Gemini"
        case .openRouter: "OpenRouter"
        case .ollama: "Ollama"
        case .lmStudio: "LM Studio"
        case .own: "Own address"
        }
    }

    /// Nil for one that the person has to give.
    public var address: ServerAddress? {
        let text: String? = switch self {
        case .openAI: "https://api.openai.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"
        case .openRouter: "https://openrouter.ai/api/v1"
        case .ollama: "http://localhost:11434/v1"
        case .lmStudio: "http://localhost:1234/v1"
        case .own: nil
        }
        return text.flatMap { try? ServerAddress($0) }  // `ServerAddressTests` reads them all
    }

    public var keyUse: KeyUse {
        switch self {
        case .openAI, .gemini, .openRouter: .needed
        case .lmStudio, .own: .possible
        case .ollama: .none
        }
    }

    /// Where the person gets a key.
    public var keyPage: String? {
        switch self {
        case .openAI: "https://platform.openai.com/api-keys"
        case .gemini: "https://aistudio.google.com/apikey"
        case .openRouter: "https://openrouter.ai/keys"
        case .ollama, .lmStudio, .own: nil
        }
    }

    /// Whoever it is in the middle of a sentence.
    public var subject: String { self == .own ? "the server" : name }
}
