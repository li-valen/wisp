import AVFoundation
import WispCore
@testable import Wisp

/// Hears the script instead of a microphone.
@MainActor
final class ScriptedEars: Ears {
    var script: SpokenScript
    /// What is heard each time that the microphone opens, one after the other, and nothing more after the last one. Without this it is the same every time.
    var turns: [SpokenScript]?
    private(set) var recognitions: [ScriptedRecognition] = []
    private(set) var microphones: [ScriptedMicrophone] = []

    init(_ script: SpokenScript = SpokenScript()) { self.script = script }

    var tellsSettled: Bool { script.tellsSettled }
    /// What takes Wisp's own voice out of the sound. A test says when somebody talks over it.
    private(set) var ownVoice: OwnVoice?
    func takesOut(_ voice: OwnVoice?) { ownVoice = voice }
    /// Why nothing can be heard.
    var trouble: DictationError?
    var soundGoes: SpeechWay?
    func way() -> SpeechWay? { soundGoes }
    func check() throws { if let trouble { throw trouble } }

    func recognize(_ onHeard: @escaping @MainActor (Heard) -> Void) throws -> any Recognition {
        if let turns { (script, self.turns) = (turns.first ?? .silence, Array(turns.dropFirst())) }
        let recognition = ScriptedRecognition(script, onHeard: onHeard)
        recognitions += [recognition]
        return recognition
    }

    func microphone(
        format: AVAudioFormat, onAudio: @escaping MicrophoneFeed.AudioHandler,
        onSound: @escaping MicrophoneFeed.SoundHandler, onLive: @escaping MicrophoneFeed.LiveHandler
    ) -> any Microphone {
        let microphone = ScriptedMicrophone(script, turn: { [weak self] in self.map { ($0.script, $0.recognitions.count) } }, format: format, onAudio: onAudio, onSound: onSound, onLive: onLive)
        microphones += [microphone]
        return microphone
    }
}

/// Knows only the words that reached it in full before the sound ended.
final class ScriptedRecognition: Recognition, @unchecked Sendable {
    let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
    var isOnDevice: Bool { script.isOnDevice }
    private let script: SpokenScript
    private let onHeard: @MainActor (Heard) -> Void
    private var received: Duration = .zero
    private var known = 0
    private var tasks: [Task<Void, Error>] = []

    init(_ script: SpokenScript, onHeard: @escaping @MainActor (Heard) -> Void) {
        self.script = script
        self.onHeard = onHeard
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        received += .seconds(Double(buffer.frameLength) / format.sampleRate)
        let before = known
        known = script.spoken.prefix { $0.end <= received }.count
        if known > before { tell(Heard(text: text, certainty: script.certainty), after: script.wordLag) }
    }

    func endAudio() {
        let final = script.finalText ?? (known == 0 ? "" : text + "?")
        let news = script.error.map { Heard(error: $0) } ?? Heard(text: final, isFinal: true, certainty: script.certainty)
        tell(news, after: script.finalLag)
    }

    func cancel() { tasks.forEach { $0.cancel() } }

    private var text: String { script.spoken.prefix(known).map(\.text).joined(separator: " ") }

    private func tell(_ news: Heard, after wait: Duration) {
        let onHeard = onHeard
        tasks += [Task { @MainActor in
            try await Task.sleep(for: wait)
            onHeard(news)
        }]
    }
}

/// Delivers the script's voice, then a quiet room, until it is stopped. Like a real one it hands over each piece of sound
/// some time after it was made, and what is still on its way when it is stopped is lost.
@MainActor
final class ScriptedMicrophone: Microphone {
    private(set) var stoppedAt: ContinuousClock.Instant?
    private let script: SpokenScript
    /// What is said now, and how often the recognizer has begun. A microphone can stay open for several questions.
    private let turn: @MainActor () -> (script: SpokenScript, number: Int)?
    private let buffer: AVAudioPCMBuffer
    private let onAudio: MicrophoneFeed.AudioHandler
    private let onSound: MicrophoneFeed.SoundHandler
    private let onLive: MicrophoneFeed.LiveHandler
    private var hasAudio = false
    private var running: Task<Void, Error>?

    init(
        _ script: SpokenScript, turn: @escaping @MainActor () -> (script: SpokenScript, number: Int)? = { nil }, format: AVAudioFormat, onAudio: @escaping MicrophoneFeed.AudioHandler,
        onSound: @escaping MicrophoneFeed.SoundHandler, onLive: @escaping MicrophoneFeed.LiveHandler
    ) {
        let frames = AVAudioFrameCount((script.bufferLength / .seconds(1) * format.sampleRate).rounded())
        buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        self.turn = turn
        (self.script, self.onAudio, self.onSound, self.onLive) = (script, onAudio, onSound, onLive)
    }

    nonisolated func start() {
        MainActor.assumeIsolated {
            let startedAt = ContinuousClock.now
            running = Task {
                var (last, first) = (turn()?.number, 0)
                for number in 0... {
                    let end = startedAt + script.bufferLength * (number + 1)
                    try await Task.sleep(until: end + script.microphoneDelay, clock: .continuous)
                    onAudio(buffer)
                    if !hasAudio { onLive(true) }
                    hasAudio = true
                    if turn()?.number != last { (last, first) = (turn()?.number, number) }
                    let now = turn()?.script ?? script
                    onSound(.init(level: now.level(ofBuffer: number - first), decibels: now.decibels(ofBuffer: number - first), until: end))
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
