import AVFoundation
import Speech
import WispCore

/// What dictation needs from the Mac. Tests and the speed bench put stand-ins here.
@MainActor
protocol Ears {
    /// Throws whatever is missing for dictation. Never prompts.
    func check() throws
    /// Starts recognizing one stretch of speech. Call `check()` first.
    func recognize(_ onHeard: @escaping @MainActor (Heard) -> Void) throws -> any Recognition
    func microphone(
        format: AVAudioFormat, onAudio: @escaping MicrophoneFeed.AudioHandler,
        onLevel: @escaping MicrophoneFeed.LevelHandler, onLive: @escaping MicrophoneFeed.LiveHandler
    ) -> any Microphone
}

/// News from the recognizer.
struct Heard {
    var text: String?
    var isFinal = false
    /// A pause came after this text, so the next text may start over.
    var endsStretch = false
    var error: Error?
}

protocol Recognition: Sendable {
    var format: AVAudioFormat { get }
    func append(_ buffer: AVAudioPCMBuffer)
    /// No more sound will come. The recognizer answers with its final text.
    func endAudio()
    func cancel()
}

protocol Microphone: AnyObject {
    func start()
    func stop(completion: @escaping @MainActor @Sendable (MicrophoneFeed.Report) -> Void)
}

extension MicrophoneFeed: Microphone {}

// MARK: - The Mac's own

@MainActor
final class SystemEars: Ears {
    private var recognizer: SFSpeechRecognizer?

    nonisolated init() {}

    func check() throws {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw DictationError.microphoneNotAllowed
        }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { throw DictationError.speechNotAllowed }
        guard MicrophoneFeed.defaultDevice != nil else { throw DictationError.noMicrophone }
        recognizer = recognizer ?? Self.makeRecognizer()
        guard let recognizer, recognizer.supportsOnDeviceRecognition || recognizer.isAvailable else {
            throw DictationError.recognizerUnavailable
        }
    }

    func recognize(_ onHeard: @escaping @MainActor (Heard) -> Void) throws -> any Recognition {
        guard let recognizer else { throw DictationError.recognizerUnavailable }
        return AppleRecognition(recognizer: recognizer, onHeard: onHeard)
    }

    func microphone(
        format: AVAudioFormat, onAudio: @escaping MicrophoneFeed.AudioHandler,
        onLevel: @escaping MicrophoneFeed.LevelHandler, onLive: @escaping MicrophoneFeed.LiveHandler
    ) -> any Microphone {
        MicrophoneFeed(format: format, onAudio: onAudio, onLevel: onLevel, onLive: onLive)
    }

    /// Takes the first of the user's languages that macOS can recognize, on this Mac if possible. A recognizer for
    /// another language is never a substitute: it would turn every question into nonsense.
    private static func makeRecognizer() -> SFSpeechRecognizer? {
        SpokenLanguage.recognitionLocales(preferred: Locale.preferredLanguages, current: .current).lazy
            .compactMap(recognizer(forOneOf:))
            .first
    }

    private static func recognizer(forOneOf locales: [Locale]) -> SFSpeechRecognizer? {
        let options = locales.compactMap { locale in
            SFSpeechRecognizer(locale: locale).flatMap { SpokenLanguage.isSameLanguage($0.locale, locale) ? $0 : nil }
        }
        return options.first(where: \.supportsOnDeviceRecognition) ?? options.first
    }
}

private final class AppleRecognition: Recognition, @unchecked Sendable {
    private let request = SFSpeechAudioBufferRecognitionRequest()
    private let task: SFSpeechRecognitionTask

    @MainActor
    init(recognizer: SFSpeechRecognizer, onHeard: @escaping @MainActor (Heard) -> Void) {
        request.taskHint = .dictation
        request.addsPunctuation = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        // The recognizer calls back on the main queue unless told otherwise.
        task = recognizer.recognitionTask(with: request) { result, error in
            onHeard(Heard(
                text: result?.bestTranscription.formattedString, isFinal: result?.isFinal ?? false,
                endsStretch: result?.speechRecognitionMetadata != nil, error: error
            ))
        }
    }

    var format: AVAudioFormat { request.nativeAudioFormat }

    func append(_ buffer: AVAudioPCMBuffer) { request.append(buffer) }

    func endAudio() { request.endAudio() }

    func cancel() { task.cancel() }
}
