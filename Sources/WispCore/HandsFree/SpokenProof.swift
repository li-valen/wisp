import Foundation

/// Whether somebody has really said these words. A recognizer writes whole sentences out of a silent room, and nobody is to get an answer to those. A first word
/// that is missed is far less bad.
public struct SpokenProof: Equatable, Sendable {
    /// What stood out of the room since the ear opened.
    public let voice: RoomLevel.Voice
    /// From 0 to 1. Nil if the recognizer does not say.
    public let certainty: Double?

    public init(voice: RoomLevel.Voice, certainty: Double?) { (self.voice, self.certainty) = (voice, certainty) }

    /// How long a voice has to be there for each word, and at least. The softest sentences of the trial have 0.16 seconds of it.
    static let perWord: Duration = .milliseconds(100), least: Duration = .milliseconds(200)
    /// So much a voice goes up and down at least, in decibels. That shows after a few syllables, and not in "stop".
    static let swing = 1.0, swingShows: Duration = .milliseconds(600)
    /// Real sentences have 0.82 and more, also softly spoken ones, and nine of ten that were read out of noise less than 0.5 (`EarsBench room`). Only a soft
    /// "Pause." had less, and that was read as another word.
    public static let certain = 0.7
    /// Nine of ten that were read out of noise have less.
    public static let noise = 0.5
    /// From here on half of that will do, because the echo of a room fills the gaps between the syllables: real sentences had 0.9 there, and a hum has 0.2.
    static let sure = 0.9, swingOnceSure = 0.5
    /// In a language that nobody has used here, both have to be well above that. And where the recognizer does not say how sure it is, the voice has to do.
    static let certainAbroad = 0.9, longer = 1.5

    /// While Wisp works a mistake costs more: said clearly, and close by. What the recognizer does not say how sure it is of has to be louder still.
    /// A "stop" that stood out of everything around and was read by itself: `EarsBench work`.
    public static let certainAlone = 0.75
    static let certainAtWork = 0.9, near = 10.0, nearIfUnsure = 14.0

    public func isClear(for text: String, isKnownLanguage: Bool = true) -> Bool {
        isKnownLanguage && isEnough(for: text) && (certainty.map { $0 >= Self.certainAtWork } ?? true) && voice.above >= (certainty == nil ? Self.nearIfUnsure : Self.near)
    }

    /// What it was judged by, for the log.
    public func numbers(for text: String) -> String {
        let seconds = voice.length / .seconds(1)
        return String(format: "%d words, %.2f s of voice, swing %.1f dB, %.0f dB above the room, certainty ", HandsFreeWords.count(in: text), seconds, voice.swing, voice.above) + (certainty.map { String(format: "%.2f", $0) } ?? "unknown")
    }

    /// - Parameter isKnownLanguage: They use that language, as far as anybody knows.
    public func isEnough(for text: String, isKnownLanguage: Bool = true) -> Bool {
        let least = max(Self.least, Self.perWord * HandsFreeWords.count(in: text)) * (isKnownLanguage && certainty != nil ? 1 : Self.longer)
        let swing = isKnownLanguage && (certainty ?? 0) >= Self.sure ? Self.swingOnceSure : Self.swing
        guard voice.length >= least, voice.length < Self.swingShows || voice.swing >= swing else { return false }
        return certainty.map { $0 >= (isKnownLanguage ? Self.certain : Self.certainAbroad) } ?? true
    }
}
