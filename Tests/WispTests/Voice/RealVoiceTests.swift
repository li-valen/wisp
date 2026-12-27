import AVFoundation
import WispCore
import XCTest
@testable import Wisp

/// The real voice with the real player, written into files and never played. Skipped unless WISP_REAL_VOICE names a folder.
/// It gets the model files (about 360 MB, fetched once) in `voice`, and recordings of what was said.
///
///     WISP_REAL_VOICE=/some/folder swift test -c release -Xswiftc -enable-testing --filter RealVoiceTests
@MainActor
final class RealVoiceTests: XCTestCase {
    private var root: URL!
    private var booth: Booth!
    private let clock = ContinuousClock()

    override func setUp() async throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_REAL_VOICE"] else {
            throw XCTSkip("Set WISP_REAL_VOICE to a folder to run the real voice")
        }
        root = URL(filePath: path, directoryHint: .isDirectory)
        booth = Booth()
    }

    private func newVoice(style: VoiceStyle = VoiceStyle()) throws -> NaturalVoice {
        let folder = root.appending(path: "voice", directoryHint: .isDirectory)
        let defaults = try XCTUnwrap(UserDefaults(suiteName: root.appending(path: "settings").path))
        style.save(to: defaults)
        let booth = try XCTUnwrap(booth)
        return NaturalVoice(parts: VoiceParts(
            store: VoiceStore(folder: folder, files: VoiceFileList.files.filter(KokoroRoute.forThisMac.needs)),
            loadGuard: LoadGuard(folder: folder), problem: { VoiceSupport.problem() },
            makeSource: { _ in HuggingFace(isUserWaiting: true) }, makeVoice: { KokoroVoice(folder: $0) },
            makeOutput: { SpeechPlayer(sampleRate: KokoroVoice.sampleRate) { try booth.engine() } }
        ), defaults: defaults)
    }

    /// How long everything takes until the first answer: with an empty folder that is the cold start.
    private func ready(_ voice: NaturalVoice) async throws {
        let start = clock.now
        var steps: [String] = []
        let watching = voice.$status.sink { status in
            switch status {
            case .downloading(let share) where share > 0: return
            case .downloading: steps += ["download at \(Self.ms(start.duration(to: .now)))"]
            default: steps += ["\(status) at \(Self.ms(start.duration(to: .now)))"]
            }
        }
        voice.getReady()
        while voice.status != .ready {
            if case .failed(let reason) = voice.status { return XCTFail(reason) }
            try await Task.sleep(for: .milliseconds(5))
        }
        watching.cancel()
        print("REAL start:", steps.joined(separator: ", "), "| memory \(Self.footprint()) MB")
    }

    /// The time from a sentence to its first sound, for sentences of every length, one answer after the other.
    func testFirstSound() async throws {
        let voice = try newVoice()
        try await ready(voice)
        let sentences = try lines("sentences.txt")
        voice.speak("Warm.")
        try await silence(of: voice)
        for (number, sentence) in sentences.enumerated() {
            voice.expectSpeech()
            try await Task.sleep(for: .milliseconds(100))
            booth.startRecording()
            // Cut up as it is while Claude writes: the very first piece may end at a comma.
            let (chunker, pieces) = SpeechChunker().appending(sentence)
            let start = clock.now
            (pieces + chunker.finish()).forEach(voice.speak)
            try await silence(of: voice)
            let sound = booth.stopRecording()
            let first = try XCTUnwrap(booth.firstSound).duration(to: start)
            print("REAL first sound", Self.ms(.zero - first), "after:", sentence.prefix(60))
            try write(sound, "answer-\(String(format: "%02d", number)).wav")
        }
        print("REAL memory after", sentences.count, "answers:", Self.footprint(), "MB")
    }

    /// A whole answer, sentence by sentence, joined by the player. Then one that is stopped in the middle.
    func testAnswerAndInterruption() async throws {
        let voice = try newVoice()
        try await ready(voice)
        booth.startRecording()
        try lines("sentences.txt").forEach(voice.speak)
        try await silence(of: voice)
        let answer = booth.stopRecording()
        try write(answer, "whole-answer.wav")
        print("REAL answer:", String(format: "%.1f s", Double(answer.count) / Booth.rate), "| largest step next to silence", Self.stepNextToSilence(answer))
        booth.startRecording()
        try lines("sentences.txt").forEach(voice.speak)
        try await Task.sleep(for: .milliseconds(2_500))
        let cut = clock.now
        voice.stop()
        XCTAssertFalse(voice.isSpeaking)
        try await Task.sleep(for: .milliseconds(300))
        let sound = booth.stopRecording()
        print("REAL silent", Self.ms(cut.duration(to: try XCTUnwrap(booth.lastSound))), "after stop")
        try write(sound, "interrupted.wav")
    }

    /// One recording of each voice, to choose from.
    func testVoices() async throws {
        for name in VoiceName.allCases {
            let voice = try newVoice(style: VoiceStyle(name: name))
            try await ready(voice)
            booth.startRecording()
            ["Hi, I'm \(name.displayName).", "Hold Control and Option, ask about your screen, then let go.",
             "It's 10:30 AM, and the file you exported is 3.5 GB."].forEach(voice.speak)
            try await silence(of: voice)
            try write(booth.stopRecording(), "voice-\(name.rawValue).wav")
        }
    }

    /// How long it is silent when the macOS voice has to take over in the middle of an answer.
    func testTakeover() async throws {
        let rig = try await VoiceRig.ready()
        defer { rig.remove() }
        rig.voice.when("Then choose Export.", .fail)
        let speaker = Speaker(natural: rig.natural) { SilentSynthesizer() }
        speaker.prepare()
        try await Task.sleep(for: .seconds(1))
        let firstSound = expectation(description: "the macOS voice is heard")
        nonisolated(unsafe) var heard = ContinuousClock.now
        SilentSynthesizer.onFirstSound = { _ in
            heard = .now
            firstSound.fulfill()
        }
        defer { SilentSynthesizer.onFirstSound = nil }
        speaker.expectAnswer(to: "How do I export this?")
        speaker.enqueue("Open the File menu.")
        speaker.enqueue("Then choose Export.")
        try await until("the first is made") { rig.output.waiting.count == 1 && rig.voice.said.count == 2 }
        try await Task.sleep(for: .milliseconds(200))
        let ended = clock.now
        rig.output.finishAll()
        await fulfillment(of: [firstSound], timeout: 5)
        print("REAL takeover:", Self.ms(ended.duration(to: heard)), "after the pause that ends the last sentence of the natural voice")
    }

    /// Hundreds of sentences in a row, for crashes, failures and memory that grows. Nothing is played or recorded.
    func testEndurance() async throws {
        let voice = KokoroVoice(folder: root.appending(path: "voice"))
        try await voice.load()
        let sentences = try lines("sentences.txt").flatMap { BreathGroups.split($0) }
        var slowest = Duration.zero
        let count = 1_000
        for number in 1...count {
            let words = sentences[number % sentences.count].split(separator: " ")
            let text = words.prefix(1 + number % words.count).joined(separator: " ") + "."
            let name = VoiceName.allCases[number % VoiceName.allCases.count]
            let took = try await clock.measure {
                let speed = 0.8 + Double(number % 11) * 0.05
                let samples = try await voice.samples(for: text, name: name, speed: speed)
                XCTAssertGreaterThan(samples.count, 2_400)
            }
            slowest = max(slowest, took)
            guard number % 250 == 0 else { continue }
            print("REAL endurance:", number, "sentences, slowest", Self.ms(slowest), "| memory", Self.footprint(), "MB")
        }
    }

    // MARK: - Helpers

    private func lines(_ name: String) throws -> [String] {
        let file = root.appending(path: name)
        guard FileManager.default.fileExists(atPath: file.path) else {
            return ["Select the cells you want, then choose Chart in the toolbar.", "It is near the middle, next to the search field."]
        }
        return try String(contentsOf: file, encoding: .utf8).split(separator: "\n").map(String.init)
    }

    private func silence(of voice: NaturalVoice) async throws {
        while voice.isSpeaking { try await Task.sleep(for: .milliseconds(2)) }
        try await Task.sleep(for: .milliseconds(30))
    }

    private func write(_ samples: [Float], _ name: String) throws {
        let url = root.appending(path: "recordings/\(name)")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: Booth.rate, channels: 1))
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)))
        buffer.frameLength = AVAudioFrameCount(samples.count)
        try XCTUnwrap(buffer.floatChannelData)[0].update(from: samples, count: samples.count)
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
    }

    private static func ms(_ duration: Duration) -> String { "\(Int((duration / .milliseconds(1)).rounded())) ms" }
    /// A click is a jump out of or into silence. Speech itself has steps up to 0.8 in sounds such as "s".
    private static func stepNextToSilence(_ sound: [Float]) -> Float {
        let quiet = 48  // a millisecond
        return sound.indices.dropFirst(quiet).dropLast(quiet).filter { index in
            sound[(index - quiet)..<index].allSatisfy { abs($0) < 0.0005 } || sound[(index + 1)...(index + quiet)].allSatisfy { abs($0) < 0.0005 }
        }.map { abs(sound[$0]) }.max() ?? 0
    }

    private static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
    }
}

/// Stands in for the loudspeaker: takes 10 ms of sound from the engine every 10 ms, like a device does.
private final class Booth: @unchecked Sendable {
    static let rate = 48_000.0
    private static let frames: AVAudioFrameCount = 480

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "booth", qos: .userInteractive)
    private var current: AVAudioEngine?
    private var timer: DispatchSourceTimer?
    private var recording: [Float] = []
    private var isRecording = false
    private var first: ContinuousClock.Instant?
    private var last: ContinuousClock.Instant?

    var firstSound: ContinuousClock.Instant? { lock.withLock { first } }
    var lastSound: ContinuousClock.Instant? { lock.withLock { last } }

    func engine() throws -> AVAudioEngine {
        let engine = AVAudioEngine()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 2),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: Self.frames) else { throw SpeechEngineError.noOutput }
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: Self.frames)
        nonisolated(unsafe) let shared = (engine, buffer)
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .nanoseconds(0))
        timer.setEventHandler { [weak self] in self?.pull(from: shared.0, into: shared.1) }
        lock.withLock {
            self.timer?.cancel()
            (self.current, self.timer) = (engine, timer)
        }
        timer.activate()
        return engine
    }

    func startRecording() { lock.withLock { (recording, isRecording, first, last) = ([], true, nil, nil) } }

    func stopRecording() -> [Float] {
        lock.withLock {
            isRecording = false
            return recording
        }
    }

    private func pull(from engine: AVAudioEngine, into buffer: AVAudioPCMBuffer) {
        guard engine.isRunning, (try? engine.renderOffline(Self.frames, to: buffer)) == .success,
              let data = buffer.floatChannelData else { return }
        let sound = Array(UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)))
        let isLoud = sound.contains { abs($0) > 0.002 }
        lock.withLock {
            guard isRecording else { return }
            recording += sound
            if isLoud { (first, last) = (first ?? .now, .now) }
        }
    }
}
