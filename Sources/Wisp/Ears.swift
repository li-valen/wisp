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
        onSound: @escaping MicrophoneFeed.SoundHandler, onLive: @escaping MicrophoneFeed.LiveHandler
    ) -> any Microphone
    /// Counts from the next time on. What is being listened to goes on as it began.
    func use(_ choice: EarChoice)
    /// The one that `recognize` listened for last, or nil if nobody knows.
    var language: Locale? { get }
    /// Whether speech in that language stays on this Mac. Can take some 10 ms the first time.
    func way() -> SpeechWay?
    /// The person may have got the language for this Mac meanwhile.
    func lookAgain()
    /// What may well be said the next time, although it is seldom said.
    func expect(_ words: [String])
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
    /// If not, the sound goes to Apple first, and how long its text takes depends on the network.
    var isOnDevice: Bool { get }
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
    private var choice = EarChoice()
    private var expected: [String] = []
    private let microphones: Microphones
    private let makeSource: @Sendable () -> any SoundSource
    private var pick: MicrophonePick { MicrophonePick(chosen: choice.microphone?.id, microphones: microphones) }

    nonisolated init(microphones: Microphones = .mac, makeSource: @escaping @Sendable () -> any SoundSource = { EngineSource() }) {
        (self.microphones, self.makeSource) = (microphones, makeSource)
    }

    func use(_ choice: EarChoice) {
        if choice.language != self.choice.language { recognizer = nil }
        self.choice = choice
    }

    func expect(_ words: [String]) { expected = words }

    var language: Locale? { recognizer?.locale }

    func way() -> SpeechWay? {
        recognizer = recognizer ?? Self.makeRecognizer(for: choice.language)
        guard let recognizer else { return .notAtAll }
        return recognizer.supportsOnDeviceRecognition ? .onThisMac(recognizer.locale) : .throughApple(recognizer.locale)
    }

    func lookAgain() {
        if recognizer?.supportsOnDeviceRecognition != true { recognizer = nil }
    }

    func check() throws {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            throw DictationError.microphoneNotAllowed
        }
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { throw DictationError.speechNotAllowed }
        guard pick.find() != nil else { throw DictationError.noMicrophone }
        recognizer = recognizer ?? Self.makeRecognizer(for: choice.language)
        guard let recognizer, recognizer.supportsOnDeviceRecognition || recognizer.isAvailable else {
            throw DictationError.recognizerUnavailable
        }
    }

    func recognize(_ onHeard: @escaping @MainActor (Heard) -> Void) throws -> any Recognition {
        guard let recognizer else { throw DictationError.recognizerUnavailable }
        // These are English words, and in another language they would only be in the way.
        let isEnglish = recognizer.locale.language.languageCode == .english
        return AppleRecognition(recognizer: recognizer, expecting: isEnglish ? expected : [], onHeard: onHeard)
    }

    func microphone(
        format: AVAudioFormat, onAudio: @escaping MicrophoneFeed.AudioHandler,
        onSound: @escaping MicrophoneFeed.SoundHandler, onLive: @escaping MicrophoneFeed.LiveHandler
    ) -> any Microphone {
        MicrophoneFeed(format: format, pick: pick, makeSource: makeSource, onAudio: onAudio, onSound: onSound, onLive: onLive)
    }

    /// Takes the chosen language, or the first of the user's languages that macOS can recognize, on this Mac if possible. A recognizer for
    /// another language is never a substitute: it would turn every question into nonsense.
    private static func makeRecognizer(for chosen: String?) -> SFSpeechRecognizer? {
        if let chosen { return ListeningLanguage.offeredByMac().first { $0.id == chosen }.flatMap { recognizer(forOneOf: $0.locales) } }
        return SpokenLanguage.recognitionLocales(preferred: Locale.preferredLanguages, current: .current).lazy
            .compactMap(recognizer(forOneOf:))
            .first
    }

    nonisolated static func recognizer(forOneOf locales: [Locale]) -> SFSpeechRecognizer? {
        let options = locales.compactMap { locale in
            SFSpeechRecognizer(locale: locale).flatMap { SpokenLanguage.isSameLanguage($0.locale, locale) ? $0 : nil }
        }
        return options.first(where: \.supportsOnDeviceRecognition) ?? options.first
    }
}

private final class AppleRecognition: Recognition, @unchecked Sendable {
    private let request = SFSpeechAudioBufferRecognitionRequest()
    private let recognizer: SFSpeechRecognizer  // another language may be chosen while the last words are still on their way
    private let task: SFSpeechRecognitionTask

    @MainActor
    init(recognizer: SFSpeechRecognizer, expecting words: [String], onHeard: @escaping @MainActor (Heard) -> Void) {
        self.recognizer = recognizer
        request.taskHint = .dictation
        request.addsPunctuation = true
        request.contextualStrings = words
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

    var isOnDevice: Bool { request.requiresOnDeviceRecognition }

    func append(_ buffer: AVAudioPCMBuffer) { request.append(buffer) }

    func endAudio() { request.endAudio() }

    func cancel() { task.cancel() }
}
