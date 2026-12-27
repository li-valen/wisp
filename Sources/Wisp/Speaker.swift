import AVFoundation
import Combine

/// Chooses the best installed voice for a locale: downloaded premium and enhanced voices first, then the matching
/// region, then the voice macOS itself uses for that language.
enum VoicePicker {
    private static let roboticPrefixes = ["com.apple.eloquence.", "com.apple.speech.synthesis.voice."]

    static func best(for locale: Locale = .current) -> AVSpeechSynthesisVoice? {
        let language = locale.language.languageCode?.identifier ?? "en"
        let region = locale.region?.identifier ?? ""
        let systemVoice = AVSpeechSynthesisVoice(language: "\(language)-\(region)")
        let candidates = AVSpeechSynthesisVoice.speechVoices().filter { voice in
            voice.language.split(separator: "-").first.map(String.init) == language
                && voice.voiceTraits.isDisjoint(with: [.isNoveltyVoice, .isPersonalVoice])
        }
        func ranking(_ voice: AVSpeechSynthesisVoice) -> (Int, Int, Int, Int, String) {
            rank(voice, region: region, systemVoice: systemVoice)
        }
        return candidates.max { ranking($0) < ranking($1) } ?? systemVoice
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

/// Speaks sentences in the order they arrive, with a voice installed on this Mac.
///
/// `isSpeaking` is true from the first `enqueue` until the queue is empty, so it can turn false between two sentences
/// if the second one has not arrived yet.
@MainActor
final class Speaker: NSObject, ObservableObject {
    @Published private(set) var isSpeaking = false

    private var synthesizer: AVSpeechSynthesizer?
    private var queue: [AVSpeechUtterance] = []
    private var voice: AVSpeechSynthesisVoice?
    private var voiceChanges: AnyCancellable?

    override init() {
        super.init()
        voiceChanges = NotificationCenter.default
            .publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.voice = nil }
    }

    func enqueue(_ sentence: String) {
        let text = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        // The synthesizer may never report the end of an utterance it has nothing to say for.
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return }

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = currentVoice()
        queue += [utterance]
        isSpeaking = true
        currentSynthesizer().speak(utterance)
    }

    /// Stops at once and forgets everything queued. The next sentence gets a new synthesizer, because one that is still
    /// stopping can swallow what it is given next.
    func stop() {
        guard !queue.isEmpty else { return }
        synthesizer?.delegate = nil
        synthesizer?.stopSpeaking(at: .immediate)
        synthesizer = nil
        queue = []
        isSpeaking = false
    }

    private func currentVoice() -> AVSpeechSynthesisVoice? {
        if let voice { return voice }
        let best = VoicePicker.best()
        voice = best
        return best
    }

    private func currentSynthesizer() -> AVSpeechSynthesizer {
        if let synthesizer { return synthesizer }
        let created = AVSpeechSynthesizer()
        created.delegate = self
        synthesizer = created
        return created
    }

    private func ended(_ utterance: AVSpeechUtterance) {
        guard queue.contains(where: { $0 === utterance }) else { return }
        queue = queue.filter { $0 !== utterance }
        if queue.isEmpty { isSpeaking = false }
    }
}

extension Speaker: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        endLater(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        endLater(utterance)
    }

    private nonisolated func endLater(_ utterance: AVSpeechUtterance) {
        nonisolated(unsafe) let utterance = utterance  // only its identity is used
        DispatchQueue.main.async { self.ended(utterance) }
    }
}
