import Foundation

/// What the person chose to be heard with. Nil is what macOS would take.
struct EarChoice: Equatable, Sendable {
    struct Microphone: Equatable, Sendable {
        /// Of the device, and not its number, which changes.
        let id: String
        /// For the time when it is not connected.
        let name: String
    }

    var microphone: Microphone?
    /// The id of a `ListeningLanguage`.
    var language: String?
    /// Whether macOS turns speech into text, and not Wisp's own model.
    var hearsWithMac = false

    private enum Key {
        static let microphone = "microphone", microphoneName = "microphoneName", language = "listensFor", hearsWithMac = "hearsWithMac"
    }

    static func saved(in defaults: UserDefaults) -> EarChoice {
        let id = defaults.string(forKey: Key.microphone)
        return EarChoice(
            microphone: id.map { Microphone(id: $0, name: defaults.string(forKey: Key.microphoneName) ?? "The microphone you chose") },
            language: defaults.string(forKey: Key.language), hearsWithMac: defaults.bool(forKey: Key.hearsWithMac)
        )
    }

    func save(in defaults: UserDefaults) {
        defaults.set(microphone?.id, forKey: Key.microphone)
        defaults.set(microphone?.name, forKey: Key.microphoneName)
        defaults.set(language, forKey: Key.language)
        defaults.set(hearsWithMac, forKey: Key.hearsWithMac)
    }
}

/// Where speech is turned into text.
enum SpeechWay: Equatable, Sendable {
    case onThisMac(Locale), throughApple(Locale)
    /// macOS cannot recognize the language, or none of the person's.
    case notAtAll
}

extension Ears {
    func use(_ choice: EarChoice) {}
    func takesOut(_ voice: OwnVoice?) {}
    var language: Locale? { nil }
    func way() -> SpeechWay? { nil }
    func lookAgain() {}
    func expect(_ words: [String]) {}
    var model: EarModel? { nil }
    var tellsSettled: Bool { false }
}
