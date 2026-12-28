import AVFoundation
import Combine
import WispCore

/// Speaks sentences in the order they arrive, with a voice that fits the language of the answer: the natural voice where it
/// is ready and knows the language, otherwise one that is installed on this Mac.
///
/// An answer that the natural voice cannot go on with is finished by the macOS voice, which then keeps it to the end.
/// `isSpeaking` is true from the first `enqueue` until the queue is empty, paused or not, so it can turn false between
/// two sentences if the second one has not arrived yet.
@MainActor
final class Speaker: NSObject, ObservableObject {
    @Published private(set) var isSpeaking = false
    /// Called when the first sound of an answer is about to be heard, which can be long after its sentence was handed over.
    var onFirstSound: (() -> Void)?

    /// Any voice can say it, whatever its language.
    private static let rehearsal = "1"

    let natural: NaturalVoice?
    private let makeSynthesizer: () -> AVSpeechSynthesizer
    private var synthesizer: AVSpeechSynthesizer?
    /// What the macOS voice has to say. The natural voice keeps its own list.
    private var queue: [AVSpeechUtterance] = []
    /// The part of `queue` that the synthesizer does not have yet: sentences that arrived during a pause, because an idle
    /// synthesizer cannot be paused, and those that wait for the natural voice to finish.
    private var held: [AVSpeechUtterance] = []
    private var isPaused = false
    /// One answer changes its voice once at most.
    private var staysWithMac = false
    /// Everything since the last `stop()`. A whole answer tells its language better than one short sentence.
    private var answer = ""
    private var question = ""
    /// Whether there was any sound since the last `stop()`.
    private var isHeard = false
    /// One voice per locale. An entry without a voice means that none is installed.
    private var voices: [String: AVSpeechSynthesisVoice?] = [:]
    private var voiceChanges: AnyCancellable?

    init(natural: NaturalVoice? = nil, makeSynthesizer: @escaping () -> AVSpeechSynthesizer = { AVSpeechSynthesizer() }) {
        self.natural = natural
        self.makeSynthesizer = makeSynthesizer
        super.init()
        natural?.onHandedBack = { [weak self] in self?.takeOver($0) }
        natural?.onQuiet = { [weak self] in self?.naturalVoiceEnded() }
        natural?.onPlay = { [weak self] in self?.soundStarted() }
        voiceChanges = NotificationCenter.default
            .publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.voices = [:]
                self?.prepare()
            }
    }

    /// Gets the voices ready, so that the next answer starts without a delay. A synthesizer takes a third of a second to say
    /// its first word and hardly any time after that, so it says one into memory, where nobody hears it. That is also done
    /// when the natural voice is ready, because the macOS voice has to step in without a gap.
    func prepare() {
        natural?.getReady()
        guard queue.isEmpty else { return }
        let utterance = AVSpeechUtterance(string: Self.rehearsal)
        utterance.voice = usersVoice
        currentSynthesizer().write(utterance) { _ in }
    }

    /// What the next sentences answer, which tells their language where they do not. Lasts until `stop()`.
    func expectAnswer(to question: String) {
        self.question = question
        natural?.expectSpeech()
    }

    func enqueue(_ sentence: String) {
        let text = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        // The synthesizer may never report the end of an utterance it has nothing to say for.
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return }

        answer += text + " "
        isSpeaking = true
        let language = SpokenLanguage.locale(ofAnswer: answer, to: question, user: user)
        if let natural, !staysWithMac, natural.canSpeak(text, in: language) {
            natural.speak(text)
        } else {
            sayWithMac(text, in: language)
        }
    }

    /// How far it is, in letters and digits of all that it was given: the last one but one of the sentence that is being said, or else all
    /// that was said.
    var place: Int {
        let unheard = natural?.unheard ?? []
        let isSaying = unheard.isEmpty ? queue.count > held.count : natural?.isPlaying == true
        let left = (unheard + queue.map(\.speechString)).dropFirst(isSaying ? 1 : 0)
        return max(0, answer.letterCount - left.reduce(0) { $0 + $1.letterCount } - (isSaying ? 1 : 0))
    }

    /// All that it was given since the last `stop()`, in the same letters.
    var given: Int { answer.letterCount }

    /// Falls silent at once but keeps its place, for a key press that may turn out not to be a question.
    func pause() {
        guard !isPaused else { return }
        isPaused = true
        natural?.pause()
        // Pausing the silent word would keep the synthesizer from ever saying the next sentence.
        if queue.count > held.count { synthesizer?.pauseSpeaking(at: .immediate) }
    }

    /// Continues after `pause()`. Does nothing when it was not paused, or was stopped since.
    func resume() {
        guard isPaused else { return }
        isPaused = false
        natural?.resume()
        synthesizer?.continueSpeaking()
        sayHeld()
    }

    /// Stops at once and forgets everything queued. The next sentence gets a new synthesizer, because one that is still
    /// stopping can swallow what it is given next. It is made ready right away.
    func stop() {
        isPaused = false
        staysWithMac = false
        (question, answer, isHeard) = ("", "", false)
        natural?.stop()
        held = []
        if isSpeaking { isSpeaking = false }
        guard !queue.isEmpty else { return }
        synthesizer?.delegate = nil
        synthesizer?.stopSpeaking(at: .immediate)
        synthesizer = nil
        queue = []
        prepare()
    }

    /// Before Wisp quits. Nothing can be said after that.
    func shutdown() {
        stop()
        natural?.turnOff()
    }

    // MARK: - The macOS voice

    private var user: Locale { SpokenLanguage.user(preferred: Locale.preferredLanguages, current: .current) }
    private var usersVoice: AVSpeechSynthesisVoice? { installedVoice(for: user) }

    private func sayWithMac(_ text: String, in language: Locale) {
        staysWithMac = true
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = installedVoice(for: language) ?? usersVoice
        utterance.rate = natural?.style.macRate ?? AVSpeechUtteranceDefaultSpeechRate
        queue += [utterance]
        held += [utterance]
        sayHeld()
    }

    private func sayHeld() {
        guard !isPaused, natural?.isSpeaking != true else { return }
        let next = held
        held = []
        next.forEach { currentSynthesizer().speak($0) }
    }

    private func takeOver(_ sentences: [String]) {
        let language = SpokenLanguage.locale(ofAnswer: answer, to: question, user: user)
        sentences.forEach { sayWithMac($0, in: language) }
    }

    private func naturalVoiceEnded() {
        sayHeld()
        isSpeaking = !queue.isEmpty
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

    private func soundStarted() {
        guard !isHeard else { return }
        isHeard = true
        onFirstSound?()
    }

    private func ended(_ utterance: AVSpeechUtterance) {
        guard queue.contains(where: { $0 === utterance }) else { return }
        queue = queue.filter { $0 !== utterance }
        if queue.isEmpty { isSpeaking = false }
    }
}

extension Speaker: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        nonisolated(unsafe) let utterance = utterance  // only its identity is used
        DispatchQueue.main.async { if self.queue.contains(where: { $0 === utterance }) { self.soundStarted() } }
    }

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
