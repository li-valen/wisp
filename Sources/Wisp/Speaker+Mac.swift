import AVFoundation
import WispCore

/// The macOS voice: what it has to say, and how far it is.
extension Speaker {
    var user: Locale { language ?? SpokenLanguage.user(preferred: Locale.preferredLanguages, current: .current) }
    var usersVoice: AVSpeechSynthesisVoice? { installedVoice(for: user) }

    func sayWithMac(_ text: String, in language: Locale) {
        staysWithMac = true
        queueForMac(text, voice: installedVoice(for: language) ?? usersVoice)
        sayHeld()
    }

    func queueForMac(_ text: String, voice: AVSpeechSynthesisVoice?) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = natural?.style.macRate ?? AVSpeechUtteranceDefaultSpeechRate
        queue += [utterance]
        held += [utterance]
    }

    func sayHeld() {
        guard !isPaused, natural?.isSpeaking != true else { return }
        let next = held
        held = []
        next.forEach { currentSynthesizer().speak($0) }
    }

    func takeOver(_ sentences: [String]) {
        let language = SpokenLanguage.locale(ofAnswer: answer, to: question, user: user)
        sentences.forEach { sayWithMac($0, in: language) }
    }

    func naturalVoiceEnded() {
        sayHeld()
        isSpeaking = !queue.isEmpty
    }

    func installedVoice(for locale: Locale) -> AVSpeechSynthesisVoice? {
        if let known = voices[locale.identifier] { return known }
        let best = VoicePicker.best(for: locale)
        voices = voices.merging([locale.identifier: best]) { _, new in new }
        return best
    }

    func currentSynthesizer() -> AVSpeechSynthesizer {
        if let synthesizer { return synthesizer }
        let created = makeSynthesizer()
        created.delegate = self
        synthesizer = created
        return created
    }

    func soundStarted() {
        guard !isHeard else { return }
        isHeard = true
        onFirstSound?()
    }

    func ended(_ utterance: AVSpeechUtterance) {
        guard queue.contains(where: { $0 === utterance }) else { return }
        queue = queue.filter { $0 !== utterance }
        if queue.isEmpty { isSpeaking = false } else { onMove?() }
    }
}
