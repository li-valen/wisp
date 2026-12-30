import Foundation

/// A model as its provider names it.
public struct OtherModel: Equatable, Sendable, Codable {
    /// What it is asked for by.
    public let id: String
    /// For people, if the provider has one.
    public let name: String?
    /// Nil if the provider does not say.
    public let seesPictures: Bool?

    public init(id: String, name: String? = nil, seesPictures: Bool? = nil) { (self.id, self.name, self.seesPictures) = (id, name, seesPictures) }

    public func seeing(_ seesPictures: Bool?) -> OtherModel { OtherModel(id: id, name: name, seesPictures: seesPictures) }

    /// Parts of the names of models that make sound, pictures or numbers. Most lists have them among the others and do not say so.
    private static let silent = [
        "embed", "whisper", "tts", "transcribe", "moderation", "realtime", "audio", "dall-e", "image", "imagen", "sora", "veo", "rerank",
    ]

    /// Whether it is worth offering. The person can still type the name of any other.
    public var talks: Bool { !Self.silent.contains { id.lowercased().contains($0) } }

    // MARK: - Reading

    public struct NoList: Error {}

    private static let geminiFolder = "models/"

    /// Reads what "models" answers, by name.
    public static func list(in data: Data, from provider: OtherProvider) throws -> [OtherModel] {
        guard let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let list = answer["data"] else { throw NoList() }
        // Ollama without any model.
        if list is NSNull { return [] }
        guard let entries = list as? [[String: Any]] else { throw NoList() }
        let models = entries.compactMap { entry -> OtherModel? in
            guard let id = entry["id"] as? String, !id.isEmpty else { return nil }
            let sees = (entry["architecture"] as? [String: Any])?["input_modalities"] as? [String]
            return OtherModel(
                id: provider == .gemini && id.hasPrefix(geminiFolder) ? String(id.dropFirst(geminiFolder.count)) : id,
                name: entry["name"] as? String, seesPictures: sees.map { $0.contains("image") }
            )
        }
        return Dictionary(models.map { ($0.id, $0) }) { first, _ in first }.values
            .sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    /// What Ollama and LM Studio say about a model when they are asked for it. Nil if it is not in there.
    public static func seesPictures(_ id: String, in data: Data, from provider: OtherProvider) -> Bool? {
        guard let answer = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        switch provider {
        case .ollama: return (answer["capabilities"] as? [String])?.contains("vision")
        case .lmStudio:
            let entry = (answer["models"] as? [[String: Any]])?.first { $0["key"] as? String == id }
            return (entry?["capabilities"] as? [String: Any])?["vision"] as? Bool
        case .openAI, .gemini, .openRouter, .own: return nil
        }
    }
}
