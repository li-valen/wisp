import Foundation
@testable import Wisp

/// How a scripted question sounds, and how fast the recognizer is. The times of the recognizer are assumptions, not
/// measurements of Apple's.
struct SpokenScript {
    struct Word {
        let text: String
        let start: Duration, end: Duration

        /// In milliseconds after the key press.
        init(_ text: String, _ times: ClosedRange<Int>) {
            (self.text, start, end) = (text, .milliseconds(times.lowerBound), .milliseconds(times.upperBound))
        }
    }

    static let words = ["Where", "do", "I", "find", "the", "chart", "button"]
    /// How far each 100 ms of a voice are from its average, in decibels. Measured on a question spoken by a macOS voice.
    private static let swing = [1.0, 2, -3, 4, 1, -1, -3, 2, 2, -1, -8, 1, -1, -3, -1, -1, 1]

    /// When the last word ends, counted from the key press.
    var voiceEnds: Duration = .milliseconds(400)
    /// How long the recognizer takes to turn a word into text, and to give its final text once the sound has ended.
    var wordLag: Duration = .milliseconds(250)
    var finalLag: Duration = .milliseconds(300)
    /// What the recognizer had heard by then, if it is not the words that reached it.
    var finalText: String?
    var error: DictationError?
    /// How sure the recognizer is of what it writes.
    var certainty: Double? = 0.95
    var isOnDevice = true
    /// The recognizer says by itself when words have settled. A test says it for it.
    var tellsSettled = false
    /// Words with pauses between them. Without this, the words above fill the time until `voiceEnds`.
    var timedWords: [Word]?
    /// Average loudness in decibels below full scale.
    var voice = -26.0, room = -55.0
    /// The engine of a Mac hands over sound in pieces of 100 ms, whatever a tap asks for. The delay is what the built-in
    /// microphone reports. A wireless one has more.
    var bufferLength: Duration = .milliseconds(100)
    var microphoneDelay: Duration = .milliseconds(30)

    var spoken: [Word] {
        if let timedWords { return timedWords }
        let length = Int(voiceEnds / .milliseconds(1))
        return Self.words.enumerated().map { index, word in
            Word(word, length * index / Self.words.count...length * (index + 1) / Self.words.count)
        }
    }

    /// Nobody says a word.
    static var silence: SpokenScript {
        var script = SpokenScript()
        script.timedWords = []
        return script
    }

    /// What the meter shows for one piece of sound.
    func level(ofBuffer number: Int) -> Double { MicrophoneFeed.meterLevel(of: Float(pow(10, decibels(ofBuffer: number) / 20))) }

    func decibels(ofBuffer number: Int) -> Double {
        let start = bufferLength * number, end = start + bufferLength
        let voiced = spoken.map { max(min($0.end, end) - max($0.start, start), .zero) }.reduce(.zero, +)
        let voicePower = pow(10, (voice + Self.swing[number % Self.swing.count]) / 10) * (voiced / bufferLength)
        return 10 * log10(voicePower + pow(10, room / 10))
    }
}
