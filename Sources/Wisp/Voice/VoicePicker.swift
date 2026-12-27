import AVFoundation

/// Chooses the best installed voice for a locale: downloaded premium and enhanced voices first, then the matching
/// region, then the voice macOS itself uses for that language.
enum VoicePicker {
    private static let roboticPrefixes = ["com.apple.eloquence.", "com.apple.speech.synthesis.voice."]

    /// Returns nil when no installed voice speaks the language.
    static func best(for locale: Locale) -> AVSpeechSynthesisVoice? {
        let language = locale.language.languageCode?.identifier ?? "en"
        let region = locale.region?.identifier ?? ""
        let systemVoice = AVSpeechSynthesisVoice(language: "\(language)-\(region)")
        // macOS can file a voice under another code: Hong Kong's is "yue-HK", although the locale is "zh_HK".
        let spoken = systemVoice.map { code(of: $0) } ?? language
        let candidates = AVSpeechSynthesisVoice.speechVoices().filter { voice in
            code(of: voice) == spoken && voice.voiceTraits.isDisjoint(with: [.isNoveltyVoice, .isPersonalVoice])
        }
        func ranking(_ voice: AVSpeechSynthesisVoice) -> (Int, Int, Int, Int, String) {
            rank(voice, region: region, systemVoice: systemVoice)
        }
        return candidates.max { ranking($0) < ranking($1) } ?? systemVoice
    }

    private static func code(of voice: AVSpeechSynthesisVoice) -> String {
        voice.language.split(separator: "-").first.map(String.init) ?? voice.language
    }

    private static func rank(
        _ voice: AVSpeechSynthesisVoice, region: String, systemVoice: AVSpeechSynthesisVoice?
    ) -> (Int, Int, Int, Int, String) {
        let isRobotic = roboticPrefixes.contains { voice.identifier.hasPrefix($0) }
        return (
            voice.quality.rawValue,
            voice.language.hasSuffix("-\(region)") ? 1 : 0,
            voice.identifier == systemVoice?.identifier ? 1 : 0,
            isRobotic ? 0 : 1,
            voice.identifier  // keeps the choice stable between launches
        )
    }
}

