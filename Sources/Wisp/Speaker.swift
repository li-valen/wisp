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
    @Published private(set) var isSpeaking = false {
        didSet {
            guard !isSpeaking else { return }
            captions.voiceEnded()
            onMove?()
        }
    }
    /// Called when the first sound of an answer is about to be heard, which can be long after its sentence was handed over.
    var onFirstSound: (() -> Void)?
    /// Called when `place` may have moved on: another piece or slip is there, or all of it was said.
    var onMove: (() -> Void)?
    /// The one that was chosen to talk to Wisp in, for answers that do not say theirs. Nil to go by the Mac.
    var language: Locale?

    /// Any voice can say it, whatever its language.
    private static let rehearsal = "1"
    private static let listenPause: Duration = .milliseconds(150)

    let natural: NaturalVoice?
    /// Has the sentences instead when nobody could hear them.
    let paper = WrittenVoice()
    /// Shows what is being said, while the answer shows nothing else.
    private(set) lazy var captions = Captions(on: paper)
    var hearing = Hearing { false }
    /// Settled with the first sentence. An answer goes from the voice to paper once at most, and nil means that nothing was said yet.
    private var isWriting: Bool?
    /// One line in a new voice is being said, or waits to be.
    private(set) var isSampling = false
    var sampling: Task<Void, Never>?
    /// Looks whether the Mac is still heard, while something is being said.
    private var listening: Task<Void, Never>?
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
        natural?.onPlay = { [weak self] in
            self?.soundStarted()
            self?.voiceMoved()
        }
        natural?.onTurn = { [weak self] in self?.voiceMoved() }
        paper.onRead = { [weak self] in self?.isSpeaking = false }
        paper.onTurn = { [weak self] in self?.onMove?() }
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
        hearing.lookAhead(isNew: true)
        if hearing.isVoiceWanted() { natural?.expectSpeech() }
    }

    /// The first word of an answer is here, so its first sentence is not far.
    func answerBegins() {
        paper.answerBegins()
        if isWriting != true { hearing.lookAhead(isNew: false) }
    }

    func enqueue(_ sentence: String) {
        let text = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        // The synthesizer may never report the end of an utterance it has nothing to say for.
        guard text.contains(where: { $0.isLetter || $0.isNumber }) else { return }

        answer += text + " "
        paper.answerBegins()
        if isWriting != true, !isSampling, !isSpeaking { isWriting = !hearing.isPossible }
        isSpeaking = true
        if isWriting == true { return paper.add(text) }
        captions.add(text)
        keepListening()
        let language = SpokenLanguage.locale(ofAnswer: answer, to: question, user: user)
        if let natural, !staysWithMac, natural.canSpeak(text, in: language) {
            natural.speak(text)
        } else {
            sayWithMac(text, in: language)
        }
    }

    // MARK: - How far it is

    /// In letters and digits of all that it was given since the last `stop()`: the last one but one of the sentence or slip that is there now, or else all
    /// that was said or read. Marks come by this, whether anybody hears the answer or reads it, and captions turn by it.
    var place: Int {
        let (now, isThere) = (unheard.first?.letterCount ?? 0, isWriting == true ? paper.isReading : isHeardNow)
        return passed + (isThere ? max(0, now - 1) : 0)
    }

    /// All that it was given, in the same letters.
    var given: Int { answer.letterCount }

    /// All of it before what is there now.
    private var passed: Int { max(0, given - unheard.reduce(0) { $0 + $1.letterCount }) }

    /// What was not said or read to its end, in its order. The first of it counts as a whole.
    private var unheard: [String] { isWriting == true ? paper.unread : (natural?.unheard ?? []) + queue.map(\.speechString) }
    private var isHeardNow: Bool { natural?.unheard.isEmpty ?? true ? queue.count > held.count : natural?.isPlaying == true }

    /// The voice begins another piece, or another word of this one.
    private func voiceMoved(past part: String = "") {
        guard isTalking else { return }
        captions.hears(at: passed + part.letterCount, breath: natural?.breath ?? BreathGroups.longest)
        onMove?()
    }

    /// Falls silent at once but keeps its place, for a key press that may turn out not to be a question.
    func pause() {
        guard !isPaused else { return }
        isPaused = true
        captions.pause()
        paper.pause()
        natural?.pause()
        // Pausing the silent word would keep the synthesizer from ever saying the next sentence.
        if queue.count > held.count { synthesizer?.pauseSpeaking(at: .immediate) }
    }

    /// Continues after `pause()`. Does nothing when it was not paused, or was stopped since.
    func resume() {
        guard isPaused else { return }
        isPaused = false
        paper.resume()
        captions.resume()
        natural?.resume()
        synthesizer?.continueSpeaking()
        sayHeld()
    }

    /// The style is another one in the middle of an answer. What is left of it is said in the new pace, from the piece on that was too fast or too slow. Call it
    /// before `resume()`.
    func changesPace() {
        guard isTalking else { return }
        guard staysWithMac else { natural?.makeAnew(); return }
        let rest = queue
        silenceMac()
        rest.forEach { queueForMac($0.speechString, voice: $0.voice) }
        sayHeld()
    }

    /// Stops at once and forgets everything queued. The next sentence gets a new synthesizer, because one that is still
    /// stopping can swallow what it is given next. It is made ready right away.
    func stop() {
        sampling?.cancel()
        reset()
    }

    private func reset() {
        listening?.cancel()
        listening = nil
        isPaused = false
        staysWithMac = false
        (question, answer, isHeard) = ("", "", false)
        (isWriting, isSampling) = (nil, false)
        captions.forget()
        paper.stop()
        if isSpeaking { isSpeaking = false }
        silence()
    }

    private func silence() {
        natural?.stop()
        silenceMac()
    }

    private func silenceMac() {
        held = []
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

    // MARK: - Paper instead of the voice

    private var isTalking: Bool { isWriting == false && isSpeaking && !isSampling }

    /// Somebody may mute the Mac while Wisp talks, also long before all of the answer is here. It looks at once, because it may have
    /// happened since the sentence before.
    private func keepListening() {
        guard listening == nil else { return }
        listening = Task { [weak self] in
            while let self, isTalking {
                await listenAgain()
                do {
                    try await Task.sleep(for: Self.listenPause)
                    try Task.checkCancellation()
                } catch { return }  // Stopped, and there may be another one by now.
            }
            self?.listening = nil
        }
    }

    /// What nobody has heard to its end goes on paper if the Mac was muted, and the voice stops. The slip that stands there stays.
    func listenAgain() async {
        guard isTalking, !isPaused, await !hearing.isStillPossible(), isTalking, !isPaused else { return }
        let rest = captions.rest ?? unheardSentences
        silence()
        isWriting = true
        captions.forget()
        rest.forEach(paper.add)
        if !paper.isReading { isSpeaking = false }
    }

    /// The natural voice takes breaths, so its pieces are not the sentences any more. But they have the same words.
    private var unheardSentences: [String] {
        let count = unheard.reduce(0) { $0 + $1.split(whereSeparator: \.isWhitespace).count }
        let (chunker, sentences) = SpeechChunker().appending(answer.split(whereSeparator: \.isWhitespace).suffix(count).joined(separator: " "))
        return sentences + chunker.finish()
    }

    /// Whether these words stand on a slip beside the ember, or will.
    func shows(_ words: String) -> Bool { paper.hasSaid(words) || captions.has(words) }

    /// Says one line aloud, also while answers are written.
    func sample(_ line: String) {
        reset()
        isSampling = true
        natural?.expectSpeech()
        enqueue(line)
    }

    /// The natural voice was chosen, and it is not ready yet.
    var isVoiceComing: Bool {
        guard let natural, natural.style.name != nil else { return false }
        switch natural.status {
        case .off, .preparing, .downloading: return true
        case .ready, .failed, .unsupported: return false
        }
    }

    // MARK: - The macOS voice

    var user: Locale { language ?? SpokenLanguage.user(preferred: Locale.preferredLanguages, current: .current) }
    var usersVoice: AVSpeechSynthesisVoice? { installedVoice(for: user) }

    private func sayWithMac(_ text: String, in language: Locale) {
        staysWithMac = true
        queueForMac(text, voice: installedVoice(for: language) ?? usersVoice)
        sayHeld()
    }

    private func queueForMac(_ text: String, voice: AVSpeechSynthesisVoice?) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = natural?.style.macRate ?? AVSpeechUtteranceDefaultSpeechRate
        queue += [utterance]
        held += [utterance]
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

    func installedVoice(for locale: Locale) -> AVSpeechSynthesisVoice? {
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
        if queue.isEmpty { isSpeaking = false } else { onMove?() }
    }
}

extension Speaker: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        nonisolated(unsafe) let utterance = utterance  // only its identity is used
        DispatchQueue.main.async {
            guard self.queue.contains(where: { $0 === utterance }) else { return }
            self.soundStarted()
            self.voiceMoved()
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange, utterance: AVSpeechUtterance
    ) {
        let part = (utterance.speechString as NSString).substring(to: range.location)
        nonisolated(unsafe) let utterance = utterance  // only its identity is used
        DispatchQueue.main.async { if self.queue.first === utterance { self.voiceMoved(past: part) } }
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
