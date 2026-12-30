import AVFoundation
import FluidAudio
import Foundation

/// Sound at 16 kHz in one channel.
struct Recording: Sendable {
    static let sampleRate = 16_000.0

    let sentence: Sentence
    let voice: String
    let sound: [Float]

    var seconds: Double { Double(sound.count) / Self.sampleRate }
    func with(_ sound: [Float]) -> Recording { Recording(sentence: sentence, voice: voice, sound: sound) }

    /// Reads every file of a folder that is named after a sentence: "s07-voice.wav".
    static func all(in folder: URL, sentences: [Sentence]) throws -> [Recording] {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { ["wav", "caf", "m4a", "aiff"].contains($0.pathExtension) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        return try files.compactMap { file in
            let parts = file.deletingPathExtension().lastPathComponent.split(separator: "-", maxSplits: 1).map(String.init)
            guard let sentence = sentences.first(where: { $0.id == parts.first }) else { return nil }
            return Recording(sentence: sentence, voice: parts.count > 1 ? parts[1] : "own", sound: try samples(of: file))
        }
    }

    static func samples(of file: URL) throws -> [Float] {
        try AudioConverter(sampleRate: sampleRate).resampleAudioFile(file)
    }
}

/// Makes the recordings with Wisp's own voice and with the voices of macOS. Nothing is played.
struct RecordingMaker {
    static let kokoroVoices = ["af_heart", "af_bella", "am_michael", "am_fenrir"]
    static let macVoices = ["Samantha", "Daniel", "Karen", "Rishi", "Moira", "Tessa", "Reed (English (US))", "Flo (English (UK))"]
    /// Every sentence with one of each kind, which take turns.
    private static let paces = [1.0, 1.15, 0.9]

    let folder: URL
    let voiceFolder: URL

    func make(_ sentences: [Sentence]) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        AppLogger.minimumLevel = .fault
        AppLogger.mirrorsToConsole = false
        ModelHub.offlineMode = true
        let kokoro = KokoroAneManager(variant: .english, directory: voiceFolder, computeUnits: .aneTailGpu, version: .v3)
        try await kokoro.initialize(preloadVoices: Set(Self.kokoroVoices), prewarm: .stages)
        for (index, sentence) in sentences.enumerated() {
            // What is there already stays, so that new sentences can be added.
            guard !isThere(sentence) else { continue }
            let voice = Self.kokoroVoices[index % Self.kokoroVoices.count]
            let pace = Self.paces[index % Self.paces.count]
            let made = try await speak(sentence.spoken, with: kokoro, voice: voice, pace: pace)
            try write(made, rate: Double(KokoroAneConstants.sampleRate), to: folder.appending(path: "\(sentence.id)-\(voice).wav"))
            let mac = Self.macVoices[index % Self.macVoices.count]
            try Self.say(sentence.spoken, voice: mac, to: folder.appending(path: "\(sentence.id)-\(mac.prefix { $0 != " " }.lowercased()).wav"))
        }
    }

    private func isThere(_ sentence: Sentence) -> Bool {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return files.contains { $0.hasPrefix("\(sentence.id)-") }
    }

    /// The voice takes about a hundred sounds in one breath.
    private func speak(_ text: String, with kokoro: KokoroAneManager, voice: String, pace: Double) async throws -> [Float] {
        var sound: [Float] = []
        for part in Self.breaths(of: text) {
            sound += try await kokoro.synthesizeDetailed(text: part, voice: voice, speed: Float(pace)).samples
        }
        return sound
    }

    private static func breaths(of text: String) -> [String] {
        guard text.count > 90 else { return [text] }
        return text.components(separatedBy: ", ").reduce(into: [String]()) { parts, clause in
            if let last = parts.last, last.count + clause.count < 80 { parts[parts.count - 1] = "\(last), \(clause)" } else { parts.append(clause) }
        }
    }

    private func write(_ sound: [Float], rate: Double, to file: URL) throws {
        try AudioWAV.data(from: sound, sampleRate: rate).write(to: file)
    }

    /// Writes a file and plays nothing: that is what -o does.
    static func say(_ text: String, voice: String, to file: URL) throws {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/say")
        process.arguments = ["-v", voice, "-o", file.path, "--data-format=LEI16@22050", text]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
    }
}
