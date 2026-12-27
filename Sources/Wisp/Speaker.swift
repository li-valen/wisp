import AVFoundation
import Combine
import WispCore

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

/// Speaks sentences in the order they arrive, with a voice installed on this Mac that fits the language of the answer.
///
/// `isSpeaking` is true from the first `enqueue` until the queue is empty, paused or not, so it can turn false between
/// two sentences if the second one has not arrived yet.
@MainActor
final class Speaker: NSObject, ObservableObject {
    @Published private(set) var isSpeaking = false

    /// Any voice can say it, whatever its language.
    private static let rehearsal = "1"

    private let makeSynthesizer: () -> AVSpeechSynthesizer
    private var synthesizer: AVSpeechSynthesizer?
    private var queue: [AVSpeechUtterance] = []
    /// Sentences that arrived during a pause. An idle synthesizer cannot be paused, so they are held back here.
    private var held: [AVSpeechUtterance] = []
    private var isPaused = false
    /// Everything since the last `stop()`. A whole answer tells its language better than one short sentence.
    private var answer = ""
    private var question = ""
    /// One voice per locale. An entry without a voice means that none is installed.
    private var voices: [String: AVSpeechSynthesisVoice?] = [:]
    private var voiceChanges: AnyCancellable?

    init(makeSynthesizer: @escaping () -> AVSpeechSynthesizer = { AVSpeechSynthesizer() }) {
        self.makeSynthesizer = makeSynthesizer
        super.init()
        voiceChanges = NotificationCenter.default
            .publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.voices = [:]
                self?.prepare()
            }
    }

    /// Gets the voice ready, so that the next answer starts without a delay. A synthesizer takes a third of a second to say
    /// its first word and hardly any time after that, so it says one into memory, where nobody hears it.
    func prepare() {
        guard queue.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: Self.rehearsal)
        utterance.voice = usersVoice
        currentSynthesizer().write(utterance) { _ in }
    }

    /// What the next sentences answer, which tells their language where they do not. Lasts until `stop()`.
    func expectAnswer(to question: String) {
        self.question = question
    }

    func enqueue(_ sentence: String) {
        let text = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        // The synthesizer may never report the end of an utterance it has nothing to say for.
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return }

        answer += text + " "
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice(for: answer)
        queue += [utterance]
        isSpeaking = true
        if isPaused { held += [utterance] } else { currentSynthesizer().speak(utterance) }
    }

    /// Falls silent at once but keeps its place, for a key press that may turn out not to be a question.
    func pause() {
        guard !isPaused else { return }
        isPaused = true
        // Pausing the silent word would keep the synthesizer from ever saying the next sentence.
        if !queue.isEmpty { synthesizer?.pauseSpeaking(at: .immediate) }
    }

    /// Continues after `pause()`. Does nothing when it was not paused, or was stopped since.
    func resume() {
        guard isPaused else { return }
        isPaused = false
        synthesizer?.continueSpeaking()
        held.forEach { currentSynthesizer().speak($0) }
        held = []
    }

    /// Stops at once and forgets everything queued. The next sentence gets a new synthesizer, because one that is still
    /// stopping can swallow what it is given next. It is made ready right away.
    func stop() {
        isPaused = false
        (question, answer) = ("", "")
        held = []
        guard !queue.isEmpty else { return }
        synthesizer?.delegate = nil
        synthesizer?.stopSpeaking(at: .immediate)
        synthesizer = nil
        queue = []
        isSpeaking = false
        prepare()
    }

    private var user: Locale { SpokenLanguage.user(preferred: Locale.preferredLanguages, current: .current) }
    private var usersVoice: AVSpeechSynthesisVoice? { installedVoice(for: user) }

    private func voice(for text: String) -> AVSpeechSynthesisVoice? {
        installedVoice(for: SpokenLanguage.locale(ofAnswer: text, to: question, user: user)) ?? usersVoice
    }

    private func installedVoice(for locale: Locale) -> AVSpeechSynthesisVoice? {
        if let known = voices[locale.identifier] { return known }
        let best = VoicePicker.best(for: locale)
        voices = voices.merging([locale.identifier: best]) { _, new in new }
        return best
    }

    private func currentSynthesizer() -> AVSpeechSynthesizer {
        if let synthesizer { return synthesizer }
        let created = makeSynthesizer()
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
