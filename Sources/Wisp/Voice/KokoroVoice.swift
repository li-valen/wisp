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

    private let manager: KokoroAneManager

    init(folder: URL, units: KokoroAneComputeUnits = .default) {
        Self.keepQuiet()
        manager = KokoroAneManager(variant: .english, directory: folder, computeUnits: units, version: .v3)
    }

    func load() async throws {
        await manager.setEnglishCustomLexicon(SpokenNames.pronunciations)
        try await manager.initialize(preloadVoices: Set(VoiceName.allCases.map(\.rawValue)), prewarm: .stages)
    }

    func samples(for text: String, name: VoiceName, speed: Double) async throws -> [Float] {
        let result = try await manager.synthesizeDetailed(text: SpokenText.reading(of: text), voice: name.rawValue, speed: Float(speed))
        guard result.samples.allSatisfy(\.isFinite) else { throw KokoroVoiceError.noise }
        return result.samples
    }

    /// What the model is given, for tests that check how things are read.
    func phonemes(for text: String) async throws -> String { try await manager.phonemes(for: SpokenText.reading(of: text)) }

    /// FluidAudio's warnings can quote words of an answer, and without its files it would fetch them on its own.
    private static func keepQuiet() {
        AppLogger.minimumLevel = .fault
        AppLogger.mirrorsToConsole = false
        ModelHub.offlineMode = true
    }
}

enum KokoroVoiceError: Error { case noise }

/// Which Macs can run the natural voice. A crash inside Core ML takes all of Wisp with it, so a system that is known for it
/// is left out.
enum VoiceSupport {
    /// Nil when it can run here, otherwise the reason to show.
    static func problem(
        on system: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion, isAppleSilicon: Bool = isAppleSilicon
    ) -> String? {
        guard isAppleSilicon else { return "The natural voice needs a Mac with Apple silicon." }
        guard system.majorVersion >= 15 else { return "The natural voice needs macOS 15 or later." }
        // An error in Apple's BNNS can end the app there. macOS 26.6 fixed it (FluidAudio issues 817 and 844).
        if system.majorVersion == 26, (4...5).contains(system.minorVersion) {
            return "This version of macOS can crash with the natural voice. Update to macOS 26.6 to use it."
        }
        return nil
    }

    static var isAppleSilicon: Bool {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }
}
