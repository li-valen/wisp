import AVFoundation
import FluidAudio
import XCTest
@testable import Wisp
import WispCore

/// The real voice, written into files and never played. Skipped unless WISP_REAL_VOICE names a folder, which gets the model
/// files (about 360 MB, fetched once) and the recordings.
@MainActor
final class RealVoiceTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_REAL_VOICE"] else {
            throw XCTSkip("Set WISP_REAL_VOICE to a folder to run the real voice")
        }
        root = URL(filePath: path, directoryHint: .isDirectory)
    }

    private var route: KokoroRoute {
        ProcessInfo.processInfo.environment["WISP_VOICE_ROUTE"] == "ane" ? .neuralEngine : .graphics
    }

    func testRoute() async throws {
        let clock = ContinuousClock()
        let store = VoiceStore(folder: root.appending(path: "voice"), files: VoiceFileList.files.filter(route.needs))
        let fetching = try await clock.measure { try await store.complete(from: HuggingFace(isUserWaiting: true)) { _ in } }
        print("BENCH fetch", fetching)
        print("BENCH memory before", Self.footprint(), "MB")
        let voice = KokoroVoice(folder: root.appending(path: "voice"), route: route)
        print("BENCH load", try await clock.measure { try await voice.load() })
        print("BENCH memory loaded", Self.footprint(), "MB")
        for text in Self.sentences {
            var times: [Duration] = []
            var samples: [Float] = []
            for _ in 0..<5 {
                times += [try await clock.measure { samples = try await voice.samples(for: text, name: .heart, speed: 1) }]
            }
            let trimmed = SpeechTrim.trimmed(samples, sampleRate: 24_000, pause: SpeechTrim.pause(after: text))
            let ms = times.map { Int($0 / .milliseconds(1)) }
            print("BENCH", ms, "ms;", String(format: "%.2f s raw, %.2f s kept;", Double(samples.count) / 24_000, Double(trimmed.count) / 24_000), text)
        }
        print("BENCH memory after", Self.footprint(), "MB")
    }

    func testReading() async throws {
        let voice = KokoroVoice(folder: root.appending(path: "voice"), route: route)
        try await voice.load()
        let file = root.appending(path: "reading.txt")
        for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n") {
            print("READ \(line)\n  ->  \(SpokenText.reading(of: String(line)))\n  ->  \(try await voice.phonemes(for: String(line)))")
        }
    }

    /// Every line of sentences.txt as a recording, the way an answer sounds: cut into breaths, trimmed and joined.
    func testRecording() async throws {
        let voice = KokoroVoice(folder: root.appending(path: "voice"), route: route)
        try await voice.load()
        for name in VoiceName.allCases {
            let lines = try String(contentsOf: root.appending(path: "sentences.txt"), encoding: .utf8).split(separator: "\n")
            for (number, line) in lines.enumerated() where name == .heart || number < 3 {
                var sound: [Float] = []
                for piece in BreathGroups.split(String(line)) {
                    let raw = try await voice.samples(for: piece, name: name, speed: 1)
                    sound += SpeechTrim.trimmed(raw, sampleRate: KokoroVoice.sampleRate, pause: SpeechTrim.pause(after: piece))
                }
                let url = root.appending(path: "recordings/\(name.rawValue)-\(String(format: "%02d", number)).wav")
                try Self.write(sound, to: url)
            }
        }
    }

    private static func write(_ samples: [Float], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: KokoroVoice.sampleRate, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)))
        buffer.frameLength = AVAudioFrameCount(samples.count)
        try XCTUnwrap(buffer.floatChannelData)[0].update(from: samples, count: samples.count)
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: KokoroVoice.sampleRate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
        ]
        try AVAudioFile(forWriting: url, settings: settings).write(from: buffer)
    }

    static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
    }

    static let sentences = [
        "Yes.",
        "Click the Export button.",
        "Select the cells you want, then choose Chart in the toolbar.",
        "Your next meeting is the design review at four.",
        "The river was quiet that morning, and nobody spoke until the boats came in.",
        "You can change the size of the picture in the inspector on the right side of the window.",
        "Air scatters blue light much more than red, so blue reaches your eyes from every part of the sky at once.",
        "Although the storm had passed by midnight, the river kept rising for two more days, and the town council finally ordered everyone living near the old mill to move to higher ground.",
    ]
}
