import AVFoundation
import WispCore
@testable import Wisp

/// How a scripted question sounds. The times of the recognizer are assumptions, not measurements of Apple's.
struct SpokenScript {
    static let words = ["Where", "do", "I", "find", "the", "chart", "button"]

    /// When the last word ends, counted from the key press.
    var voiceEnds: Duration = .milliseconds(400)
    /// How long the recognizer takes to turn a word into text, and to give its final text once the sound has ended.
    var wordLag: Duration = .milliseconds(250)
    var finalLag: Duration = .milliseconds(300)
    /// What the recognizer had heard by then, if it is not the words above.
    var finalText: String?
    var error: DictationError?
}

/// Hears the script instead of a microphone.
@MainActor
final class ScriptedEars: Ears {
    var script: SpokenScript
    private(set) var recognitions: [ScriptedRecognition] = []
    private(set) var microphones: [ScriptedMicrophone] = []

    init(_ script: SpokenScript = SpokenScript()) { self.script = script }

    func check() throws {}

    func recognize(_ onHeard: @escaping @MainActor (Heard) -> Void) throws -> any Recognition {
        let recognition = ScriptedRecognition(script, onHeard: onHeard)
        recognitions += [recognition]
        return recognition
    }

    func microphone(
        format: AVAudioFormat, onAudio: @escaping MicrophoneFeed.AudioHandler,
        onLevel: @escaping MicrophoneFeed.LevelHandler, onLive: @escaping MicrophoneFeed.LiveHandler
    ) -> any Microphone {
        let microphone = ScriptedMicrophone(voiceEnds: script.voiceEnds, onLevel: onLevel, onLive: onLive)
        microphones += [microphone]
        return microphone
    }
}

final class ScriptedRecognition: Recognition, @unchecked Sendable {
    let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
    private let script: SpokenScript
    private let onHeard: @MainActor (Heard) -> Void
    private let startedAt = ContinuousClock.now
    private var tasks: [Task<Void, Error>] = []

    @MainActor
    init(_ script: SpokenScript, onHeard: @escaping @MainActor (Heard) -> Void) {
        self.script = script
        self.onHeard = onHeard
        let count = SpokenScript.words.count
        tasks = (1...count).map { number in
            let time = script.voiceEnds * number / count + script.wordLag
            return Task { @MainActor in
                try await Task.sleep(for: time)
                onHeard(Heard(text: SpokenScript.words.prefix(number).joined(separator: " ")))
            }
        }
    }

    func append(_ buffer: AVAudioPCMBuffer) {}

    func endAudio() {
        let (script, onHeard) = (script, onHeard)
        let end = max(.now, startedAt + script.voiceEnds) + script.finalLag
        tasks += [Task { @MainActor in
            try await Task.sleep(until: end)
            let text = script.finalText ?? SpokenScript.words.joined(separator: " ") + "?"
            onHeard(Heard(text: script.error == nil ? text : nil, isFinal: script.error == nil, error: script.error))
        }]
    }

    func cancel() { tasks.forEach { $0.cancel() } }
}

/// Reports a voice until the script's last word ends, then a quiet room. It runs until it is stopped.
@MainActor
final class ScriptedMicrophone: Microphone {
    private static let bufferLength: Duration = .milliseconds(46)
    private static let voice = 0.7, room = 0.05

    private(set) var stoppedAt: ContinuousClock.Instant?
    private let voiceEnds: Duration
    private let onLevel: MicrophoneFeed.LevelHandler
    private let onLive: MicrophoneFeed.LiveHandler
    private var hasAudio = false
    private var running: Task<Void, Error>?

    init(voiceEnds: Duration, onLevel: @escaping MicrophoneFeed.LevelHandler, onLive: @escaping MicrophoneFeed.LiveHandler) {
        self.voiceEnds = voiceEnds
        self.onLevel = onLevel
        self.onLive = onLive
    }

    nonisolated func start() {
        MainActor.assumeIsolated {
            let startedAt = ContinuousClock.now
            running = Task {
                while true {
                    try await Task.sleep(for: Self.bufferLength)
                    if !hasAudio { onLive(true) }
                    hasAudio = true
                    onLevel(startedAt.duration(to: .now) < voiceEnds ? Self.voice : Self.room)
                }
            }
        }
    }

    nonisolated func stop(completion: @escaping @MainActor @Sendable (MicrophoneFeed.Report) -> Void) {
        MainActor.assumeIsolated {
            stoppedAt = stoppedAt ?? .now
            running?.cancel()
            let report = MicrophoneFeed.Report(isStopped: true, isLive: false, hasAudio: hasAudio)
            DispatchQueue.main.async { completion(report) }
        }
    }
}

/// Renders every sentence with the real voice into memory instead of playing it.
final class SilentSynthesizer: AVSpeechSynthesizer, @unchecked Sendable {
    /// Called on any thread with the first sound of each sentence, and with each sentence as it is handed over.
    nonisolated(unsafe) static var onFirstSound: ((String) -> Void)?
    nonisolated(unsafe) static var onSpeak: ((String) -> Void)?

    /// Writing speaks internally, with the sound sent elsewhere.
    private var isWriting = false

    override func write(_ utterance: AVSpeechUtterance, toBufferCallback callback: @escaping BufferCallback) {
        isWriting = true
        defer { isWriting = false }
        super.write(utterance, toBufferCallback: callback)
    }

    override func speak(_ utterance: AVSpeechUtterance) {
        if isWriting { return super.speak(utterance) }
        let text = utterance.speechString
        Self.onSpeak?(text)
        nonisolated(unsafe) var isFirst = true
        // Tells the delegate when it is done, as speaking does.
        write(utterance) { buffer in
            guard isFirst, (buffer as? AVAudioPCMBuffer)?.frameLength ?? 0 > 0 else { return }
            isFirst = false
            Self.onFirstSound?(text)
        }
    }
}

extension PermissionReader {
    static let allGranted = PermissionReader(
        screen: { true }, microphone: { true }, speech: { true }, accessibility: { true }
    )
}
