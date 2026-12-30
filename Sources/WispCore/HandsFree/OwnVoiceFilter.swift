import Foundation

/// The sound of the microphone without Wisp's own voice, and whether somebody talks over that. Only the thread of the microphone uses it, which is why it can change.
public final class OwnVoiceFilter {
    public typealias Instant = ContinuousClock.Instant

    public struct Heard: Equatable, Sendable {
        /// Without what Wisp has said. As many samples as came in, but for a few that wait for the next ones.
        public let samples: [Float]
        /// When the last of them was made.
        public let until: Instant
        /// Somebody has begun to talk over Wisp, so long before that.
        public let begunBefore: Duration?
        /// Whether it is known what Wisp has just said.
        public let knowsVoice: Bool
    }

    public static let sampleRate = 16_000.0
    /// The clock of the microphone and that of the loudspeaker are never quite the same.
    private static let longestSlip = 0.004, correction = 0.02

    private let played: PlayedSound
    private var echo = EchoCanceller(), over = OverTalk()
    private var heardBand = VoiceBand(sampleRate: sampleRate), playedBand = VoiceBand(sampleRate: sampleRate)
    /// What does not fill a block yet.
    private var waiting: [Float] = []
    /// Where in the sound of the loudspeaker the next block is.
    private var place: Double?

    public init(_ played: PlayedSound) { self.played = played }

    public func hear(_ samples: [Float], until: Instant) -> Heard {
        let all = waiting + samples, blocks = all.count / EchoCanceller.block, used = blocks * EchoCanceller.block
        let start = until - .seconds(Double(all.count) / Self.sampleRate)
        follow(start)
        let cleaned = (0..<blocks).flatMap { index in block(Array(all[index * EchoCanceller.block ..< (index + 1) * EchoCanceller.block])) }
        waiting = Array(all[used...])
        let length = Double(EchoCanceller.block) / Self.sampleRate
        return Heard(samples: cleaned, until: start + .seconds(Double(used) / Self.sampleRate), begunBefore: over.begunAgo.map { .seconds(Double($0) * length) }, knowsVoice: played.hasSound)
    }

    /// It talks on, because nobody had said anything.
    public func wasMistaken() { over = over.mistaken }
    public func beginsAnew() { over = over.anew }

    private func follow(_ start: Instant) {
        guard let right = played.place(at: start) else { return place = nil }
        guard let place, abs(right - place) <= Self.longestSlip * played.sampleRate else { return self.place = right }
        self.place = place + (right - place) * Self.correction
    }

    private func block(_ heard: [Float]) -> [Float] {
        let speech = place.map { played.sound(from: $0, count: heard.count, sampleRate: Self.sampleRate) } ?? [Float](repeating: 0, count: heard.count)
        place = place.map { $0 + Double(heard.count) * played.sampleRate / Self.sampleRate }
        let left = echo.cleaned(heard, of: speech)
        over = over.hearing(left: Self.loudness(left, in: &heardBand), played: Self.loudness(speech, in: &playedBand))
        return left
    }

    private static func loudness(_ sound: [Float], in band: inout VoiceBand) -> Double { sound.withUnsafeBufferPointer { band.decibels(of: [$0]) } }
}
