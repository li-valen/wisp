import CryptoKit
import Foundation
import WispCore
@testable import Wisp

/// Makes a short tone for every sentence, or fails, waits and hangs when told to.
final class FakeVoice: SentenceVoice, @unchecked Sendable {
    static let sampleRate = 24_000.0
    static let tone = [Float](repeating: 0.5, count: 2_400)

    enum Behavior { case speak, fail, silence, hang }
    struct Failure: Error {}

    private let lock = NSLock()
    private var behaviors: [String: Behavior] = [:]
    private var log: [String] = []
    private var paces: [Double] = []
    private var isBroken = false
    private var letterTime: Duration = .zero

    /// How long it takes for each letter. Without this it is done at once.
    func take(_ letterTime: Duration) { lock.withLock { self.letterTime = letterTime } }
    var said: [String] { lock.withLock { log } }
    var speeds: [Double] { lock.withLock { paces } }
    func when(_ text: String, _ behavior: Behavior) { lock.withLock { behaviors[text] = behavior } }
    func breakLoading(_ isBroken: Bool = true) { lock.withLock { self.isBroken = isBroken } }

    func load() async throws {
        if lock.withLock({ isBroken }) { throw Failure() }
    }

    func samples(for text: String, name: VoiceName, speed: Double) async throws -> [Float] {
        let behavior = lock.withLock {
            log += [text]
            paces += [speed]
            return behaviors[text] ?? .speak
        }
        switch behavior {
        case .speak:
            try await Task.sleep(for: lock.withLock { letterTime } * text.count)
            return Self.tone
        case .silence: return [Float](repeating: 0, count: 2_400)
        case .fail: throw Failure()
        case .hang:
            try await Task.sleep(for: .seconds(60))
            return Self.tone
        }
    }
}

/// Notes what it is asked to play. Sentences end when the test says so.
@MainActor
final class FakeOutput: SpeechOutput {
    var onPlayed: ((Int) -> Void)?
    var onFailure: ((Error) -> Void)?
    private(set) var log: [String] = []
    private(set) var waiting: [Int] = []
    /// Nobody has to say when a sentence was heard.
    var endsAtOnce = false
    /// Nil, as if nobody knew what is played.
    var played: PlayedSound?

    func wake() { log += ["wake"] }
    func play(_ samples: [Float], id: Int) {
        log += ["play"]
        waiting += [id]
        if endsAtOnce { Task { finishNext() } }
    }
    func pause() { log += ["pause"] }
    func resume() { log += ["resume"] }
    func stop() {
        log += ["stop"]
        waiting = []
    }

    func finishNext() {
        guard !waiting.isEmpty else { return }
        onPlayed?(waiting.removeFirst())
    }

    func finishAll() { while !waiting.isEmpty { finishNext() } }
}

/// Hands out files from memory instead of the network.
final class FakeSource: VoiceDownloading, @unchecked Sendable {
    private let lock = NSLock()
    private var contents: [String: Data]
    private var log: [String] = []
    private var delay: Duration

    init(_ contents: [String: Data], delay: Duration = .zero) { (self.contents, self.delay) = (contents, delay) }

    var fetched: [String] { lock.withLock { log } }
    func put(_ data: Data, at path: String) { lock.withLock { contents[path] = data } }

    func download(_ file: VoiceFile, to target: URL, onBytes: @escaping @Sendable (Int) -> Void) async throws {
        let (data, delay) = lock.withLock {
            log += [file.path]
            return (contents[file.path], self.delay)
        }
        try await Task.sleep(for: delay)
        guard let data else { throw VoiceFileError.badReply(404) }
        onBytes(data.count / 2)
        try data.write(to: target)
        onBytes(data.count)
    }
}

extension VoiceFile {
    static func sample(_ path: String, _ data: Data) -> VoiceFile {
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        return VoiceFile(size: data.count, sha256: hash, revision: "r", path: path)
    }
}

/// A natural voice made of stand-ins, in a folder of its own.
@MainActor
struct VoiceRig {
    static let path = "ANE-v3/fast/Model.mlpackage/weights.bin"
    static let data = Data("weights".utf8)

    let folder: URL
    let voice = FakeVoice()
    let output = FakeOutput()
    let source = FakeSource([path: data])
    let defaults: UserDefaults
    let natural: NaturalVoice

    init(
        problem: String? = nil, makingLimit: Duration? = nil, style: VoiceStyle = VoiceStyle(),
        now: @escaping () -> ContinuousClock.Instant = { .now }
    ) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "wisp-voice-\(UUID().uuidString)", directoryHint: .isDirectory)
        self.folder = folder
        let defaults = try XCTUnwrapped(UserDefaults(suiteName: folder.appending(path: "settings").path))
        style.save(to: defaults)
        self.defaults = defaults
        let (voice, output, source) = (voice, output, source)
        natural = NaturalVoice(parts: VoiceParts(
            store: VoiceStore(folder: folder, files: [.sample(Self.path, Self.data)]), loadGuard: LoadGuard(folder: folder),
            problem: { problem }, makeSource: { _ in source }, makeVoice: { _ in voice }, makeOutput: { output }
        ), defaults: defaults, makingLimit: makingLimit, now: now)
    }

    static func ready(makingLimit: Duration? = nil, now: @escaping () -> ContinuousClock.Instant = { .now }) async throws -> VoiceRig {
        let rig = try VoiceRig(makingLimit: makingLimit, now: now)
        rig.natural.getReady()
        try await until("the voice is ready") { rig.natural.status == .ready }
        return rig
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }
}

struct Missing: Error, CustomStringConvertible { let description: String }

func XCTUnwrapped<T>(_ value: T?) throws -> T {
    guard let value else { throw Missing(description: "a value is missing") }
    return value
}

@MainActor
func until(_ what: String, _ condition: @MainActor () async -> Bool) async throws {
    for _ in 0..<400 {
        if await condition() { return }
        try await Task.sleep(for: .milliseconds(5))
    }
    throw Missing(description: "It never happened that \(what)")
}
