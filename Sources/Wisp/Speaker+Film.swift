import AVFoundation
import WispCore
import WispVideo

/// The voice of a film: an answer read once more, into memory, where nobody hears it.
extension Speaker {
    /// Nil when nothing was said.
    func narration(of words: String) -> Narration.Source? {
        let (chunker, first) = SpeechChunker().appending(words)
        let sentences = first + chunker.finish()
        guard !sentences.isEmpty else { return nil }
        let language = SpokenLanguage.locale(ofAnswer: words, to: "", user: user)
        return natural?.narration(of: sentences, in: language) ?? MacNarrator.reading(
            sentences, voice: (installedVoice(for: language) ?? usersVoice)?.identifier, rate: natural?.style.macRate ?? AVSpeechUtteranceDefaultSpeechRate
        )
    }
}

extension NaturalVoice {
    /// Nil when this voice cannot read all of it now.
    func narration(of sentences: [String], in language: Locale) -> Narration.Source? {
        guard let speaking, sentences.allSatisfy({ canSpeak($0, in: language) }) else { return nil }
        let pieces = sentences.flatMap { BreathGroups.split($0, longest: longestPiece) }
        return Narration.reading(pieces, sampleRate: speaking.sampleRate, speaking.speak)
    }
}
