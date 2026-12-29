import CoreML
import FluidAudio
import Foundation

/// What a recording says, and how sure the model is of it.
public struct ReadSpeech: Equatable, Sendable {
    /// A piece of a word, as the model writes it.
    public struct Piece: Equatable, Sendable {
        public let text: String
        /// In seconds from the start.
        public let start: Double, end: Double
        /// From 0 to 1.
        public let confidence: Double

        public init(text: String, start: Double, end: Double, confidence: Double) {
            (self.text, self.start, self.end, self.confidence) = (text, start, end, confidence)
        }
    }

    public static let nothing = ReadSpeech(text: "", pieces: [])

    public let text: String
    public let pieces: [Piece]

    public init(text: String, pieces: [Piece]) { (self.text, self.pieces) = (text, pieces) }

    /// How sure the model was of all of it, from 0 to 1. Nil without any words.
    public var certainty: Double? { pieces.isEmpty ? nil : pieces.map(\.confidence).reduce(0, +) / Double(pieces.count) }
}

/// Reads a whole recording at once.
public protocol SpeechReading: Sendable {
    /// - Parameters:
    ///   - sound: One channel at 16 kHz.
    ///   - language: Such as "en".
    ///   - words: What may well have been said, although it is seldom said.
    func read(_ sound: [Float], in language: String?, expecting words: [String]) async throws -> ReadSpeech
    /// Lets go of all that was read. Called after each hold.
    func forget() async
}

extension SpeechReading {
    public func forget() async {}
}

public enum ParakeetError: Error { case notHere(String) }

/// Which Parakeet it is. Both run just as fast.
public enum ParakeetKind: String, Sendable, CaseIterable {
    /// Version 2 of NVIDIA's own, which has only ever learned English.
    case english
    /// Ultra, for 25 languages. A hint of the language only keeps other alphabets out: English that is spoken quickly comes out as German or Portuguese now and then.
    case european

    /// What it was trained for, from its model card. FluidAudio's own list has a few more, which it was not.
    public var languages: Set<String> {
        switch self {
        case .english: ["en"]
        case .european: ["bg", "hr", "cs", "da", "nl", "en", "et", "fi", "fr", "de", "el", "hu", "it", "lv", "lt", "mt", "pl", "pt", "ro", "sk", "sl", "es", "sv", "ru", "uk"]
        }
    }

    fileprivate var version: AsrModelVersion { self == .english ? .v2 : .ultra }
}

/// Parakeet on the Neural Engine, run by FluidAudio from files that are here already. It never uses the network.
public final class Parakeet: SpeechReading {
    public static let sampleRate = Double(ASRConstants.sampleRate)
    /// What any of them knows.
    public static let languages = ParakeetKind.european.languages
    /// The model refuses anything shorter.
    static let shortest = ASRConstants.minimumRequiredSamples(forSampleRate: ASRConstants.sampleRate)

    private let manager: AsrManager

    /// Takes seconds the first time on a Mac, because Core ML gets the model ready for its chip then, and much less after that.
    public init(folder: URL, kind: ParakeetKind = .european, units: MLComputeUnits = .cpuAndNeuralEngine) async throws {
        Self.keepQuiet()
        guard FileManager.default.fileExists(atPath: folder.path) else { throw ParakeetError.notHere(folder.lastPathComponent) }
        let models = try await Task.detached(priority: .userInitiated) {
            try AsrModels.loadLocal(from: folder, version: kind.version, encoderComputeUnits: units)
        }.value
        manager = AsrManager(models: models)
    }

    /// Every part has worked once before anybody waits for it: the first reading takes ten times as long as the next ones.
    public func rehearsed() async throws -> Parakeet {
        _ = try await read([Float](repeating: 0, count: Self.shortest), in: nil, expecting: [])
        return self
    }

    public func read(_ sound: [Float], in language: String?, expecting words: [String]) async throws -> ReadSpeech {
        guard !sound.isEmpty else { return .nothing }
        await manager.setCustomVocabulary(words.map { CustomVocabularyTerm(text: $0) })
        // Something as short as "no" can be shorter than what the model takes. It fills up with silence itself after that.
        let enough = sound.count >= Self.shortest ? sound : sound + [Float](repeating: 0, count: Self.shortest - sound.count)
        var state = try TdtDecoderState(decoderLayers: await manager.decoderLayerCount)
        let result = try await manager.transcribe(enough, decoderState: &state, language: language.flatMap(Language.init(rawValue:)))
        let pieces = (result.tokenTimings ?? []).map {
            ReadSpeech.Piece(text: $0.token, start: $0.startTime, end: $0.endTime, confidence: Double($0.confidence))
        }
        return ReadSpeech(text: result.text, pieces: pieces)
    }

    /// FluidAudio keeps the arrays that it has copied the sound into, to use them again.
    public func forget() async { await manager.reset() }

    /// FluidAudio's notes can quote what was said, and without its files it would fetch them on its own.
    private static func keepQuiet() {
        AppLogger.minimumLevel = .fault
        AppLogger.mirrorsToConsole = false
        ModelHub.offlineMode = true
    }
}
