import FluidAudio
import Foundation
import WispCore

/// Turns a sentence into sound.
protocol SentenceVoice: Sendable {
    static var sampleRate: Double { get }
    /// Gets ready to speak without a delay. Takes seconds the first time and well under one after that.
    func load() async throws
    /// The whole sentence in one channel, or an error and nothing at all.
    func samples(for text: String, name: VoiceName, speed: Double) async throws -> [Float]
}

/// Kokoro 82M on the Neural Engine, run by FluidAudio from files that `VoiceStore` checked. It never uses the network.
struct KokoroVoice: SentenceVoice {
    static let sampleRate = Double(KokoroAneConstants.sampleRate)

    private static let rehearsal = "Wisp is ready at 10:30."
    private static let audible: Float = 0.05

    private let manager: KokoroAneManager

    init(folder: URL, route: KokoroRoute = .forThisMac) {
        Self.keepQuiet()
        manager = KokoroAneManager(variant: .english, directory: folder, computeUnits: route.units, version: .v3)
    }

    func load() async throws {
        await manager.setEnglishCustomLexicon(SpokenNames.pronunciations)
        try await manager.initialize(preloadVoices: Set(VoiceName.allCases.map(\.rawValue)), prewarm: .stages)
        // Every part has worked once before anybody waits for it.
        let rehearsal = try await samples(for: Self.rehearsal, name: .heart, speed: 1)
        guard rehearsal.contains(where: { abs($0) > Self.audible }) else { throw KokoroVoiceError.silence }
    }

    func samples(for text: String, name: VoiceName, speed: Double) async throws -> [Float] {
        // Sentences are cut before they get here. This is for one that became much longer when it was written out.
        let parts = BreathGroups.split(try await phonemes(for: text), longest: Self.longestPart(at: speed))
        var samples: [Float] = []
        for part in parts {
            let made = try await manager.synthesizeFromPhonemesDetailed(part, voice: name.rawValue, speed: Float(speed)).samples
            guard made.allSatisfy(\.isFinite) else { throw KokoroVoiceError.noise }
            samples += parts.count == 1 ? made : SpeechTrim.trimmed(made, sampleRate: Self.sampleRate, pause: SpeechTrim.pause(after: part))
        }
        return samples
    }

    /// The largest fast model holds 240 frames. A sound takes 2.3 of them at normal speed, and a sentence 20 more. The rest is
    /// room for sentences that take longer, which differ more when they are spoken slowly.
    private static func longestPart(at speed: Double) -> Int { min(120, Int((speed < 1 ? 80 : 84) * speed)) }

    /// What the model is given to say.
    func phonemes(for text: String) async throws -> String { try await manager.phonemes(for: SpokenText.reading(of: text)) }

    /// FluidAudio's warnings can quote words of an answer, and without its files it would fetch them on its own.
    private static func keepQuiet() {
        AppLogger.minimumLevel = .fault
        AppLogger.mirrorsToConsole = false
        ModelHub.offlineMode = true
    }
}

enum KokoroVoiceError: Error { case noise, silence }
